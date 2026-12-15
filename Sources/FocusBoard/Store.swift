import AppKit
import Pal
import Foundation

/// The app's own data: Today, focus time, ticked tasks for undo, settings. In data.json in the app
/// folder, or the file config.json names ("dataFile"). Markdown board lines are never changed
/// except when a task is ticked off or added.
struct Sidecar: Codable {
    struct Entry: Codable {
        var key: String       // TodoItem.id
        var title: String
        var start: Date
        var seconds: Int
        var board: String? = nil     // for undo
        var raw: String? = nil       // the line before ticking
        var doneRaw: String? = nil   // the line as written when ticking
    }
    struct Settings: Codable {
        var workMinutes = 25
        var shortBreakMinutes = 5
        var longBreakMinutes = 15
        var longBreakEvery = 4
        var palBows = true
        var blockReminders = true
        var blockAutoFocus = true
        var focusDND = false

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Settings()
            workMinutes = try c.decodeIfPresent(Int.self, forKey: .workMinutes) ?? d.workMinutes
            shortBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .shortBreakMinutes) ?? d.shortBreakMinutes
            longBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .longBreakMinutes) ?? d.longBreakMinutes
            longBreakEvery = try c.decodeIfPresent(Int.self, forKey: .longBreakEvery) ?? d.longBreakEvery
            palBows = try c.decodeIfPresent(Bool.self, forKey: .palBows) ?? d.palBows
            blockReminders = try c.decodeIfPresent(Bool.self, forKey: .blockReminders) ?? d.blockReminders
            blockAutoFocus = try c.decodeIfPresent(Bool.self, forKey: .blockAutoFocus) ?? d.blockAutoFocus
            focusDND = try c.decodeIfPresent(Bool.self, forKey: .focusDND) ?? d.focusDND
        }
    }
    var today: [String] = []          // TodoItem ids, in order
    var log: [Entry] = []             // focused work time per task
    var completed: [Entry] = []       // tasks ticked off from the app
    var pomodoros: [Date] = []        // end time of each full focus period
    var plan: [PlanBlock] = []        // the Day tab: time blocks, today and the days ahead
    var settings = Settings()

    init() {}
    // tolerant decoding: a field added later must not wipe the file
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        today = try c.decodeIfPresent([String].self, forKey: .today) ?? []
        log = try c.decodeIfPresent([Entry].self, forKey: .log) ?? []
        completed = try c.decodeIfPresent([Entry].self, forKey: .completed) ?? []
        pomodoros = try c.decodeIfPresent([Date].self, forKey: .pomodoros) ?? []
        plan = try c.decodeIfPresent([PlanBlock].self, forKey: .plan) ?? []
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
    }
}

enum Phase: Equatable {
    case work, shortBreak, longBreak
    var label: String { self == .work ? "Focus" : self == .shortBreak ? "Short break" : "Long break" }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var config = AppConfig.load()
    private(set) var source: TaskSource = LocalSource(url: AppPaths.tasks, fallbackQuadrant: "delete")
    var sidecarURL: URL {
        ProcessInfo.processInfo.environment["FOCUSBOARD_SIDECAR"].map(expand) ?? config.dataURL
    }

    @Published private(set) var boards: [Board] = []
    @Published private(set) var items: [String: [TodoItem]] = [:]   // board id -> open items
    @Published var data = Sidecar()
    @Published var error: String?

    // focus session
    @Published private(set) var focusing = false
    @Published private(set) var running = false
    @Published private(set) var phase: Phase = .work
    @Published private(set) var remaining = 0
    @Published private(set) var pomodorosToday = 0
    @Published private(set) var waitingForNext = false   // a phase ended; user starts the next one
    /// Set while focusing on a planned block: the timer runs for the block's own length, then stops.
    @Published private(set) var blockFocus: PlanBlock?

    private var ticker: Timer?
    private var refresher: Timer?
    private var workStartedAt: Date?
    private var pomodorosInCycle = 0

    // MARK: lifecycle

    func start() {
        if let p = AppConfig.problem() { error = p }
        configure()
        load()
        reload()
        refresher = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { Store.shared.reload() }
        }
    }

    private func configure() {
        let fallback = config.folded.last?.id ?? config.quadrants.last?.id ?? "delete"
        if config.usesMarkdown, let md = config.markdown {
            source = MarkdownSource(config: md, fallbackQuadrant: fallback)
        } else {
            source = LocalSource(url: AppPaths.tasks, fallbackQuadrant: fallback)
        }
    }

    func reload() {
        boards = source.loadBoards()
        var all: [String: [TodoItem]] = [:]
        for b in boards { all[b.id] = source.items(of: b) }
        items = all
        pomodorosToday = countPomodorosToday()
        syncToday()
    }

    private func load() {
        if let d = try? Data(contentsOf: sidecarURL) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            do { data = try dec.decode(Sidecar.self, from: d) } catch {
                // keep a copy instead of overwriting it with empty data on the next save
                try? d.write(to: sidecarURL.appendingPathExtension("unreadable"))
                self.error = "Could not read the app data file; a copy was kept next to it with .unreadable added"
            }
        }
    }

    private func save() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        // keep 90 days of history
        let cutoff = Date().addingTimeInterval(-90 * 86400)
        data.log.removeAll { $0.start < cutoff }
        data.completed.removeAll { $0.start < cutoff }
        data.pomodoros.removeAll { $0 < cutoff }
        data.plan.removeAll { $0.start < cutoff }
        AppPaths.ensureFolder()
        do {
            try enc.encode(data).write(to: sidecarURL, options: .atomic)
        } catch {
            // in memory the change stands; say so instead of losing it silently at the next start
            self.error = "Could not save your plan and log to \(sidecarURL.path): \(error.localizedDescription)"
        }
        BlockReminders.shared.sync()
    }

    // MARK: lookups

    func item(_ key: String) -> TodoItem? {
        let board = String(key.prefix { $0 != "|" })
        return items[board]?.first { $0.id == key }
    }

    func board(_ id: String) -> Board? { boards.first { $0.id == id } }

    var todayItems: [TodoItem] { data.today.compactMap(item) }
    /// Today entries whose line is gone: ticked off or edited elsewhere.
    var missingToday: [String] { data.today.filter { item($0) == nil } }

    func isToday(_ it: TodoItem) -> Bool { data.today.contains(it.id) }

    func secondsToday(_ key: String) -> Int {
        let cal = Calendar.current
        return data.log.filter { $0.key == key && cal.isDateInToday($0.start) }.reduce(0) { $0 + $1.seconds }
            + (focusing && phase == .work && current?.id == key ? liveWorkSeconds : 0)
    }

    var completedToday: [Sidecar.Entry] { data.completed.filter { Calendar.current.isDateInToday($0.start) } }

    private var liveWorkSeconds: Int { workStartedAt.map { Int(Date().timeIntervalSince($0)) } ?? 0 }

    private func countPomodorosToday() -> Int {
        data.pomodoros.filter { Calendar.current.isDateInToday($0) }.count
    }

    // MARK: today list

    func toggleToday(_ it: TodoItem) {
        if data.today.contains(it.id) { removeFromToday(it.id) } else { data.today.append(it.id); save() }
    }

    func removeFromToday(_ key: String) {
        data.today.removeAll { $0 == key }
        data.plan.removeAll { $0.key == key && $0.done != true && Calendar.current.isDateInToday($0.start) }
        save()
    }

    func moveToday(from: IndexSet, to: Int) {
        // the list view shows only the live items; map back onto data.today
        var live = todayItems.map(\.id)
        live.move(fromOffsets: from, toOffset: to)
        data.today = live + missingToday
        save()
    }

    func clearMissing() {
        data.today = todayItems.map(\.id)
        save()
    }

    func complete(_ it: TodoItem) {
        guard let b = board(it.board) else { return }
        do {
            let done = try source.complete(it, in: b)
            data.completed.append(.init(key: it.id, title: it.title, start: Date(), seconds: secondsToday(it.id),
                                        board: it.board, raw: it.raw, doneRaw: done))
            data.today.removeAll { $0 == it.id }
            save()
            NSSound(named: "Glass")?.play()
        } catch {
            self.error = error.localizedDescription
        }
        reload()
    }

    /// Add a new task to a board in a quadrant, optionally straight into Today.
    func add(text: String, quadrant: String, boardID: String, toToday: Bool) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, let b = board(boardID) else { return }
        do {
            let id = try source.add(text: text, quadrant: quadrant, to: b)
            reload()
            if toToday, !id.isEmpty, !data.today.contains(id) {
                data.today.append(id)
                save()
            }
        } catch {
            self.error = "Could not add: " + error.localizedDescription
        }
    }

    /// Untick a task ticked from the app: restore it, put it back on top of Today.
    func uncomplete(_ e: Sidecar.Entry) {
        let boardID = e.board ?? String(e.key.prefix { $0 != "|" })
        guard let b = board(boardID) else { return }
        do {
            try source.uncomplete(e, in: b)
            data.completed.removeAll { $0.start == e.start && $0.key == e.key }
            data.today.removeAll { $0 == e.key }
            data.today.insert(e.key, at: 0)
            save()
        } catch {
            self.error = "Could not undo: the task changed since. " + error.localizedDescription
        }
        reload()
    }

    // MARK: focus mode

    var current: TodoItem? { todayItems.first }

    func startFocus() {
        // the task of the block running now goes first (14 Dec 2026: Today and the Day plan are one view)
        let now = Date()
        if let key = plan(on: now).first(where: { $0.done != true && $0.start <= now && now < $0.end && $0.key != nil })?.key,
           item(key) != nil, data.today.first != key {
            data.today.removeAll { $0 == key }
            data.today.insert(key, at: 0)
            save()
        }
        guard config.pomodoro, current != nil else { return }
        blockFocus = nil
        focusing = true
        if data.settings.focusDND { DoNotDisturb.turnOn() }
        beginPhase(.work)
        FocusPanel.shared.show()
    }

    func stopFocus() {
        logWork()
        ticker?.invalidate(); ticker = nil
        focusing = false; running = false; waitingForNext = false
        blockFocus = nil
        DoNotDisturb.turnOff()
        FocusPanel.shared.hide()
        save()
    }

    func togglePause() {
        if waitingForNext { nextPhase(); return }
        if running {
            logWork()
            running = false
            ticker?.invalidate(); ticker = nil
        } else {
            running = true
            if phase == .work { workStartedAt = Date() }
            startTicker()
        }
        save()
    }

    /// Done with the current task: tick it off, the timer keeps going on the next one.
    func doneCurrent() {
        if let b = blockFocus {
            // a planned block: done ends the block (a task block ticks its task off too)
            logWork()
            if b.done != true { toggleBlockDone(b) }
            stopFocus()
            return
        }
        guard let it = current else { return }
        logWork()
        complete(it)
        if running && phase == .work { workStartedAt = Date() }
        if current == nil { stopFocus() }
    }

    /// Put the current task at the end of Today and go on with the next.
    func skipCurrent() {
        guard let it = current, data.today.count > 1 else { return }
        logWork()
        data.today.removeAll { $0 == it.id }
        data.today.append(it.id)
        if running && phase == .work { workStartedAt = Date() }
        save()
    }

    private func beginPhase(_ p: Phase) {
        phase = p
        let s = data.settings
        remaining = 60 * (p == .work ? s.workMinutes : p == .shortBreak ? s.shortBreakMinutes : s.longBreakMinutes)
        waitingForNext = false
        running = true
        workStartedAt = p == .work ? Date() : nil
        startTicker()
        if p == .work && palOn {
            PalPresenter.shared.show(line: PalModel.startLines.randomElement()!)
        }
    }

    private func nextPhase() {
        if phase == .work {
            pomodorosInCycle += 1
            beginPhase(pomodorosInCycle % max(1, data.settings.longBreakEvery) == 0 ? .longBreak : .shortBreak)
        } else {
            beginPhase(.work)
        }
    }

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { Store.shared.tick() }
        }
    }

    private func tick() {
        guard running else { return }
        remaining -= 1
        if remaining <= 0, let b = blockFocus {
            // the planned block is over: stop, and the bell says so
            remaining = 0
            stopFocus()
            NSSound(named: "Hero")?.play()
            BellPresenter.shared.show(text: "Time's up: \(b.title)")
            return
        }
        if remaining <= 0 {
            remaining = 0
            ticker?.invalidate(); ticker = nil
            running = false
            if phase == .work {
                logWork(); data.pomodoros.append(Date())
                if palOn { PalPresenter.shared.show(line: PalModel.endLines.randomElement()!) }
            }
            waitingForNext = true
            NSSound(named: phase == .work ? "Hero" : "Glass")?.play()
            FocusPanel.shared.show()
            save()
            pomodorosToday = countPomodorosToday()
        }
    }

    private func logWork() {
        guard phase == .work, let start = workStartedAt else { workStartedAt = nil; return }
        // an own block (no task) logs under its own key, never against the first Today task
        let entry: (String, String)?
        if let b = blockFocus, b.key == nil { entry = ("block|\(b.id.uuidString)", b.title) }
        else { entry = current.map { ($0.id, $0.title) } }
        guard let (key, title) = entry else { workStartedAt = nil; return }
        let secs = Int(Date().timeIntervalSince(start))
        workStartedAt = nil
        guard secs >= 5 else { return }
        data.log.append(.init(key: key, title: title, start: start, seconds: secs))
    }

    /// Focus on a planned block for its own length (what is left of it), with or without a task.
    func startBlockFocus(_ b: PlanBlock) {
        guard config.pomodoro else { return }
        if let key = b.key, item(key) != nil {
            data.today.removeAll { $0 == key }
            data.today.insert(key, at: 0)
        }
        if focusing { logWork(); ticker?.invalidate(); ticker = nil }
        blockFocus = b
        focusing = true
        if data.settings.focusDND { DoNotDisturb.turnOn() }
        phase = .work
        remaining = max(60, Int(b.end.timeIntervalSinceNow))
        waitingForNext = false
        running = true
        workStartedAt = Date()
        startTicker()
        FocusPanel.shared.show()
        save()
    }

    // MARK: quadrants and tasks

    var canMove: Bool { source.canMove }
    var canEdit: Bool { source is LocalSource }

    func quadrant(_ id: String) -> QuadrantDef {
        config.allQuadrants.first { $0.id == id } ?? QuadrantDef(id: id, name: id, color: "gray")
    }

    func move(_ it: TodoItem, to quadrant: String) {
        changeLine(it) { b in try source.move(it, to: quadrant, in: b) }
    }

    /// Change a task's line on its board, then carry Today, focus time and plan blocks over to the new id:
    /// a markdown task's id is its line (14 Dec 2026). Returns the id the task has afterwards.
    @discardableResult
    private func changeLine(_ it: TodoItem, _ change: (Board) throws -> Void) -> String {
        guard let b = board(it.board) else { return it.id }
        let before = Set((items[it.board] ?? []).map(\.id))
        do { try change(b) } catch { self.error = error.localizedDescription; return it.id }
        reload()
        let after = Set((items[it.board] ?? []).map(\.id))
        let added = after.subtracting(before)
        if !after.contains(it.id), added.count == 1, let new = added.first { rekey(it.id, to: new); return new }
        return it.id
    }

    private func rekey(_ old: String, to new: String) {
        data.today = data.today.map { $0 == old ? new : $0 }
        for i in data.log.indices where data.log[i].key == old { data.log[i].key = new }
        for i in data.plan.indices where data.plan[i].key == old { data.plan[i].key = new }
        save()
    }

    /// Change the text or notes of a local task. Today and focus time follow the task (the id stays).
    func edit(_ it: TodoItem, text: String, notes: String?) {
        guard let local = source as? LocalSource, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do { try local.edit(it, text: text, notes: notes) } catch { self.error = error.localizedDescription }
        reload()
    }

    /// Rename or recolour a quadrant; written to config.json.
    func updateQuadrant(_ q: QuadrantDef) {
        if let i = config.quadrants.firstIndex(where: { $0.id == q.id }) { config.quadrants[i] = q }
        else if let i = config.folded.firstIndex(where: { $0.id == q.id }) { config.folded[i] = q }
        saveConfig(config)
    }

    /// Who comes for "pal" and "posture" (gear menu, Character); written to config.json, counts from the next
    /// visit. Starts from the file as it is now, so a hand edit made while the app runs is kept.
    func setCharacter(_ c: PalCharacter) {
        var fresh = AppConfig.load()
        fresh.character = c.setting
        saveConfig(fresh)
        config.character = c.setting
    }

    func resetQuadrants() {
        config.quadrants = QuadrantDef.classic
        saveConfig(config)
    }

    private func saveConfig(_ c: AppConfig) {
        do { try c.save() } catch { self.error = "Could not save the settings: " + error.localizedDescription }
    }

    private var palOn: Bool { config.pal && data.settings.palBows }

    // MARK: settings

    // MARK: day plan (the Day tab)

    /// The blocks of one day, earliest first.
    func plan(on day: Date) -> [PlanBlock] {
        data.plan.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
    }

    /// Today tasks that have no block on that day yet.
    func unplanned(on day: Date) -> [TodoItem] {
        let keys = Set(plan(on: day).compactMap(\.key))
        return todayItems.filter { !keys.contains($0.id) }
    }

    func addBlock(key: String?, title: String, start: Date, minutes: Int) {
        data.plan.append(PlanBlock(key: key, title: title, start: start, minutes: max(15, minutes)))
        save()
    }

    func updateBlock(_ id: UUID, start: Date? = nil, minutes: Int? = nil, title: String? = nil) {
        guard let i = data.plan.firstIndex(where: { $0.id == id }) else { return }
        if let start { data.plan[i].start = start }
        if let minutes { data.plan[i].minutes = max(15, minutes) }
        if let title, !title.trimmingCharacters(in: .whitespaces).isEmpty { data.plan[i].title = title }
        save()
    }

    func removeBlock(_ id: UUID) {
        data.plan.removeAll { $0.id == id }
        save()
    }

    /// Tick a block: a task block ticks its task off on the board (as the circle in Today does);
    /// an own block (lunch, gym) is only marked done. A second click on an own block undoes it.
    func toggleBlockDone(_ b: PlanBlock) {
        guard let i = data.plan.firstIndex(where: { $0.id == b.id }) else { return }
        if let key = b.key, let it = item(key) {
            data.plan[i].done = true
            complete(it)   // saves
        } else {
            data.plan[i].done = !(data.plan[i].done ?? false)
            save()
        }
    }

    // MARK: one plan for Today and the matrix (14 Dec 2026)

    /// Put a task on a day: without a time it goes on Today's "to plan" list (today only); with a time it
    /// also gets a block. A later day writes that day as the task's due date and takes it off Today.
    func plan(_ it: TodoItem, start: Date?, minutes: Int = 30) {
        let cal = Calendar.current
        var key = it.id
        let day = start ?? Date()
        if !cal.isDateInToday(day) {
            key = changeLine(it) { b in try source.setDue(it, to: day, in: b) }
            data.today.removeAll { $0 == key }
        } else if !data.today.contains(key) {
            data.today.append(key)
        }
        if let start, let fresh = item(key) {
            data.plan.removeAll { $0.key == key && $0.done != true && $0.start >= cal.startOfDay(for: Date()) }
            data.plan.append(PlanBlock(key: key, title: fresh.title, start: start, minutes: max(15, minutes)))
        }
        save()
    }

    /// Not done, not today: off Today, its open blocks from today on removed, the new day written as its
    /// due date. It stays in the matrix.
    func delay(_ it: TodoItem, to day: Date) {
        let today = Calendar.current.startOfDay(for: Date())
        data.plan.removeAll { $0.key == it.id && $0.done != true && $0.start >= today }
        data.today.removeAll { $0 == it.id }
        save()
        changeLine(it) { b in try source.setDue(it, to: day, in: b) }
    }

    /// Move a block to another day or time. A task block's task follows: its due date becomes that day,
    /// and it is on Today only when the block is today.
    func reschedule(_ block: PlanBlock, to start: Date) {
        updateBlock(block.id, start: start)
        guard let key = block.key, let it = item(key) else { return }
        let cal = Calendar.current
        if cal.isDateInToday(start) {
            if !data.today.contains(key) { data.today.append(key); save() }
        } else {
            data.today.removeAll { $0 == key }
            save()
            changeLine(it) { b in try source.setDue(it, to: start, in: b) }
        }
    }

    /// A task with a block today that is not on Today (planned on an earlier day for today) joins Today.
    private func syncToday() {
        let keys = plan(on: Date()).filter { $0.done != true }.compactMap(\.key)
        let missing = keys.filter { k in !data.today.contains(k) && item(k) != nil }
        guard !missing.isEmpty else { return }
        data.today.append(contentsOf: missing)
        save()
    }

    /// Put a task first in Today and start a focus period on it.
    func focus(on key: String) {
        guard item(key) != nil else { return }
        data.today.removeAll { $0 == key }
        data.today.insert(key, at: 0)
        save()
        if !focusing { startFocus() }
    }

    func setPalBows(_ on: Bool) { data.settings.palBows = on; save() }
    func setBlockReminders(_ on: Bool) { data.settings.blockReminders = on; save() }
    func setBlockAutoFocus(_ on: Bool) { data.settings.blockAutoFocus = on; save() }
    func setFocusDND(_ on: Bool) {
        data.settings.focusDND = on
        if on && focusing { DoNotDisturb.turnOn() }
        if !on { DoNotDisturb.turnOff() }
        save()
    }
    func setWorkMinutes(_ m: Int) { data.settings.workMinutes = m; save() }
    func setShortBreak(_ m: Int) { data.settings.shortBreakMinutes = m; save() }
    func setLongBreak(_ m: Int) { data.settings.longBreakMinutes = m; save() }
}

func clock(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}

func shortDuration(_ seconds: Int) -> String {
    let m = seconds / 60
    return m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m"
}
