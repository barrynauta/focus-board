import Pal
import ServiceManagement
import SwiftUI

struct MainView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var posture = Posture.shared
    @State private var tab = 0
    @State private var boardID = BoardsView.all
    @State private var showQuadrants = false

    init(initialTab: Int = 0) { _tab = State(initialValue: initialTab) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("", selection: $tab) {
                Text("Today (\(store.todayItems.count))").tag(0)
                Text("Matrix").tag(1)
                Text("Calendar").tag(2)
                if !Plugins.shared.cards(for: "checkin").isEmpty { Text("Check-in").tag(3) }
            }
            .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 12).padding(.bottom, 8)
            if tab == 0 { PluginCards(place: "today") }
            if tab < 2 { AddBar(boardID: boardID, toToday: tab == 0) }
            if let e = store.error {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(e).font(.caption).lineLimit(3)
                    Spacer()
                    Button("OK") { store.error = nil }.controlSize(.small)
                }
                .padding(8).background(.orange.opacity(0.12)).padding(.horizontal, 12)
            }
            switch tab {
            case 0: DayPlanView(tab: $tab)   // Today and the Day plan in one (14 Dec 2026)
            case 1: BoardsView(boardID: $boardID)
            case 3: CheckInView()   // challenge, feelings, journal, photo of the day (14 Dec 2026)
            default: CalendarTab()
            }
            Divider()
            footer
        }
        .frame(width: 680, height: windowHeight)
        .background(WindowFit(size: CGSize(width: 680, height: windowHeight)))
        .onAppear { store.reload() }
        .sheet(isPresented: $showQuadrants) { QuadrantSettings().environmentObject(store) }
    }

    /// Today (day plan) and Check-in (cards, wheel, photo) get a tall window, capped to the screen (14 Dec 2026).
    private var windowHeight: CGFloat {
        let want: CGFloat = tab == 0 || tab == 3 ? 980 : 700
        let room = (NSScreen.main?.visibleFrame.height ?? 900) - 40
        return min(want, max(600, room))
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Focus Board").font(.headline)
                Text(summary).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !store.config.pomodoro {
                EmptyView()
            } else if store.focusing {
                Button { FocusPanel.shared.show() } label: {
                    Label(clock(store.remaining), systemImage: "timer")
                }
            } else {
                Button { store.startFocus() } label: { Label("Start focus", systemImage: "play.fill") }
                    .keyboardShortcut(.return)
                    .disabled(store.todayItems.isEmpty)
            }
        }
        .padding(12)
    }

    private var summary: String {
        let done = store.completedToday.count
        let worked = store.data.log.filter { Calendar.current.isDateInToday($0.start) }.reduce(0) { $0 + $1.seconds }
        guard store.config.pomodoro else { return "\(done) done today" }
        return "\(done) done today · \(store.pomodorosToday) focus periods · \(shortDuration(worked)) focused"
    }

    private var footer: some View {
        HStack {
            Menu {
                if store.config.pomodoro { pomodoroItems; Divider() }
                if store.config.posture { postureItems; Divider() }
                if store.config.pal || store.config.posture { characterItems; Divider() }
                Toggle("Remind me of planned blocks", isOn: Binding(get: { store.data.settings.blockReminders },
                                                                    set: { store.setBlockReminders($0) }))
                if store.config.pomodoro {
                    if DoNotDisturb.available() {
                        Toggle("Do Not Disturb while focusing", isOn: Binding(get: { store.data.settings.focusDND },
                                                                             set: { store.setFocusDND($0) }))
                    } else {
                        Button("Do Not Disturb while focusing: make the two shortcuts...") {
                            NSWorkspace.shared.open(URL(string: "https://github.com/barrynauta/mac-apps/tree/main/focus-board#do-not-disturb-while-focusing")!)
                            _ = DoNotDisturb.available(refresh: true)
                        }
                    }
                    Toggle("Start the timer when a block starts", isOn: Binding(get: { store.data.settings.blockAutoFocus },
                                                                                 set: { store.setBlockAutoFocus($0) }))
                }
                Button("Quadrants...") { showQuadrants = true }
                Button("Open the data folder") { AppPaths.ensureFolder(); NSWorkspace.shared.open(AppPaths.folder) }
                Toggle("Open at login", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { on in
                        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                        store.objectWillChange.send()
                    }))
            } label: {
                if store.config.pomodoro {
                    Label("\(store.data.settings.workMinutes)/\(store.data.settings.shortBreakMinutes) min", systemImage: "gearshape")
                } else {
                    Label("Settings", systemImage: "gearshape")
                }
            }
            .menuStyle(.borderlessButton).fixedSize()
            Spacer()
            Button { store.reload() } label: { Image(systemName: "arrow.clockwise") }.help("Re-read the tasks")
            Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .padding(10)
    }

    @ViewBuilder private var pomodoroItems: some View {
                Picker("Focus", selection: Binding(get: { store.data.settings.workMinutes }, set: { store.setWorkMinutes($0) })) {
                    ForEach([15, 20, 25, 30, 45, 50, 60], id: \.self) { Text("\($0) minutes").tag($0) }
                }
                Picker("Short break", selection: Binding(get: { store.data.settings.shortBreakMinutes }, set: { store.setShortBreak($0) })) {
                    ForEach([3, 5, 10], id: \.self) { Text("\($0) minutes").tag($0) }
                }
                Picker("Long break", selection: Binding(get: { store.data.settings.longBreakMinutes }, set: { store.setLongBreak($0) })) {
                    ForEach([10, 15, 20, 30], id: \.self) { Text("\($0) minutes").tag($0) }
                }
                if store.config.pal {
                    Toggle("Pal visits at start and end of a focus period", isOn: Binding(get: { store.data.settings.palBows }, set: { store.setPalBows($0) }))
                }
    }

    /// Who comes for the bows and the posture nudges: the bear, a sheet, your own, or Random (config "character").
    @ViewBuilder private var characterItems: some View {
        Picker("Character", selection: Binding(get: { PalCharacter(setting: AppConfig.load().character) },
                                               set: { store.setCharacter($0) })) {
            ForEach(PalCharacter.all) { Text($0.name).tag($0) }
        }
        Button("Add your own character...") { Sheets.openUserFolder() }
    }

    /// Posture nudges (config "posture": true): what is next, the bear now, snooze, interval.
    @ViewBuilder private var postureItems: some View {
        Text(posture.statusLine)
        Button("Show the Pal now") { posture.showNow() }
        if posture.isSnoozed {
            Button("Resume posture nudges") { posture.resume() }
        } else {
            Button("Snooze posture nudges 1 hour") { posture.snooze(hours: 1) }
            Button("Snooze posture nudges until tomorrow") { posture.snoozeUntilTomorrow() }
        }
        Picker("Posture nudge every", selection: $posture.intervalMinutes) {
            ForEach([10, 15, 20, 30, 45, 60], id: \.self) { Text("\($0) minutes").tag($0) }
        }
    }
}

struct TodayView: View {
    @EnvironmentObject var store: Store
    @Binding var tab: Int
    @State private var showDone = false

    var body: some View {
        if store.todayItems.isEmpty && store.completedToday.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "sun.max").font(.largeTitle).foregroundStyle(.secondary)
                Text("Nothing planned for today.").foregroundStyle(.secondary)
                Button("Pick tasks from the matrix") { tab = 1 }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            List {
                Section {
                    ForEach(Array(store.todayItems.enumerated()), id: \.element.id) { idx, it in
                        TaskRow(item: it, highlight: idx == 0 && store.focusing, showBoard: true)
                            .contextMenu { TaskMenu(item: it) }
                    }
                    .onMove { store.moveToday(from: $0, to: $1) }
                } header: {
                    Text("Up next: drag to reorder, circle = done")
                }
                if !store.missingToday.isEmpty {
                    Section {
                        Button("Clear \(store.missingToday.count) task(s) done or changed elsewhere") { store.clearMissing() }
                            .buttonStyle(.link)
                    }
                }
                if !store.completedToday.isEmpty {
                    // ticked in the last minute: stay in view for an easy undo, then fold away
                    TimelineView(.periodic(from: .now, by: 5)) { ctx in
                        let recent = store.completedToday.filter { ctx.date.timeIntervalSince($0.start) < 60 }
                        let older = store.completedToday.filter { ctx.date.timeIntervalSince($0.start) >= 60 }
                        if !recent.isEmpty {
                            Section("Just done, click the check to undo") {
                                ForEach(recent, id: \.start) { DoneRow(entry: $0) }
                            }
                        }
                        if !older.isEmpty {
                            Section {
                                DisclosureGroup(isExpanded: $showDone) {
                                    ForEach(older.reversed(), id: \.start) { DoneRow(entry: $0) }
                                } label: {
                                    Text("Done today (\(older.count))").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The matrix tab: the four quadrants of config.json in a 2 x 2 grid (classic Eisenhower by default:
/// Do, Schedule, Delegate, Delete), plus any "folded" quadrants under it.
struct BoardsView: View {
    @EnvironmentObject var store: Store
    @Binding var boardID: String
    @State private var showHidden = false
    static let all = "*all*"

    private var items: [TodoItem] {
        boardID == Self.all || store.boards.count == 1
            ? store.boards.flatMap { store.items[$0.id] ?? [] } : (store.items[boardID] ?? [])
    }

    var body: some View {
        let items = self.items
        let showBoard = boardID == Self.all && store.boards.count > 1
        let q = store.config.quadrants
        let folded = store.config.folded
        let hiddenCount = items.filter { it in folded.contains { $0.id == it.quadrant } }.count
        VStack(spacing: 6) {
            if store.boards.count > 1 {
                Picker("Board", selection: $boardID) {
                    Text("All boards (\(store.boards.reduce(0) { $0 + (store.items[$1.id]?.count ?? 0) }))").tag(Self.all)
                    Divider()
                    ForEach(store.boards) { b in
                        Text("\(b.id) (\(store.items[b.id]?.count ?? 0))").tag(b.id)
                    }
                }
                .padding(.horizontal, 12)
            }
            if q.count == 4 {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        QuadrantCell(quadrant: q[0], items: items, showBoard: showBoard)
                        QuadrantCell(quadrant: q[1], items: items, showBoard: showBoard)
                    }
                    GridRow {
                        QuadrantCell(quadrant: q[2], items: items, showBoard: showBoard)
                        QuadrantCell(quadrant: q[3], items: items, showBoard: showBoard)
                    }
                }
                .padding(.horizontal, 12)
            }
            if !folded.isEmpty {
                DisclosureGroup(isExpanded: $showHidden) {
                    HStack(spacing: 6) {
                        ForEach(folded) { f in QuadrantCell(quadrant: f, items: items, showBoard: showBoard) }
                    }
                    .frame(height: 180)
                } label: {
                    Text("More: \(folded.map(\.name).joined(separator: ", ")) (\(hiddenCount))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
            }
        }
        .padding(.bottom, 8)
        // an empty grid with tasks folded away below it looks like an empty board: open "More" then
        .onAppear { openFoldedIfGridEmpty() }
        .onChange(of: boardID) { openFoldedIfGridEmpty() }
    }

    private func openFoldedIfGridEmpty() {
        let folded = Set(store.config.folded.map(\.id))
        let hidden = items.filter { folded.contains($0.quadrant) }.count
        if hidden > 0 && hidden == items.count { showHidden = true }
    }
}

/// One quadrant: header with its name and what feeds it, then the tasks, scrolling.
private struct QuadrantCell: View {
    @EnvironmentObject var store: Store
    let quadrant: QuadrantDef
    let items: [TodoItem]
    let showBoard: Bool
    @State private var dropTarget = false

    var body: some View {
        let group = sortedByDue(items.filter { $0.quadrant == quadrant.id })
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(quadrant.name).font(.subheadline.weight(.semibold))
                if let h = quadrant.hint { Text(h).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                Spacer()
                Text("\(group.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(quadrant.swiftColor.opacity(0.18))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(group) { it in
                        HStack(alignment: .top, spacing: 4) {
                            TaskRow(item: it, highlight: false, showBoard: showBoard)
                            ScheduleButton(item: it)
                        }
                        .font(.callout)
                        .contextMenu { TaskMenu(item: it) }
                        // drag a task onto another quadrant to move it (14 Dec 2026)
                        .draggable(it.id) {
                            Text(it.title).lineLimit(2).padding(6)
                                .background(quadrant.swiftColor.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
                        }
                        Divider().opacity(0.4)
                    }
                    if group.isEmpty {
                        Text("Nothing here").font(.caption).foregroundStyle(.tertiary).padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8)
            .stroke(quadrant.swiftColor.opacity(dropTarget ? 1 : 0.4), lineWidth: dropTarget ? 3 : 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .dropDestination(for: String.self) { keys, _ in
            guard store.canMove else { return false }
            var moved = false
            for k in keys {
                if let it = store.item(k), it.quadrant != quadrant.id { store.move(it, to: quadrant.id); moved = true }
            }
            return moved
        } isTargeted: { dropTarget = $0 && store.canMove }
    }
}

struct TaskRow: View {
    @EnvironmentObject var store: Store
    let item: TodoItem
    let highlight: Bool
    let showBoard: Bool
    @State private var showDetail = false
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { store.complete(item) } label: {
                Image(systemName: "circle").font(.title3).foregroundStyle(store.quadrant(item.quadrant).swiftColor)
            }
            .buttonStyle(.borderless)
            .help("Done: tick it off on the board")
            RoundedRectangle(cornerRadius: 2).fill(store.quadrant(item.quadrant).swiftColor).frame(width: 4).padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).fontWeight(highlight ? .semibold : .regular).lineLimit(2)
                    .underline(hovering, color: .secondary)
                HStack(spacing: 6) {
                    if showBoard {
                        // with one board its name says nothing: show the quadrant instead
                        Text(store.boards.count > 1 ? item.board : store.quadrant(item.quadrant).name)
                            .font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(store.quadrant(item.quadrant).swiftColor.opacity(0.15), in: Capsule())
                    }
                    if let w = item.when { Text(w).font(.caption2).foregroundStyle(.secondary) }
                    if item.inFlight { Text("in flight").font(.caption2).foregroundStyle(.blue) }
                    let s = store.secondsToday(item.id)
                    if s > 0 { Text("\(shortDuration(s)) today").font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { showDetail = true }
            .onHover { hovering = $0 }
            .popover(isPresented: $showDetail, arrowEdge: .trailing) {
                TaskDetail(item: item).environmentObject(store)
            }
            Spacer(minLength: 0)
        }
        .help("Click for all details")
        .padding(.vertical, 2)
    }
}

/// Everything about one task, shown when it is clicked. Local tasks can be edited here.
struct TaskDetail: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let item: TodoItem
    @State private var showRaw = false
    @State private var editing = false
    @State private var text = ""
    @State private var notesText = ""

    private var isLocal: Bool { item.localID != nil }

    /// The (...) notes on a markdown line, such as "added 29 Nov 2026", in order.
    private var lineNotes: [String] {
        guard !isLocal else { return [] }
        let re = try! NSRegularExpression(pattern: #"\(([^()]*)\)"#)
        let r = item.raw
        return re.matches(in: r, range: NSRange(r.startIndex..., in: r)).compactMap {
            Range($0.range(at: 1), in: r).map { String(r[$0]).trimmingCharacters(in: .whitespaces) }
        }.filter { !$0.isEmpty }
    }

    private var board: Board? { store.boards.first { $0.id == item.board } }

    var body: some View {
        let q = store.quadrant(item.quadrant)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Chip(text: q.name, color: q.swiftColor)
                if store.boards.count > 1 { Chip(text: item.board, color: .secondary) }
                if item.bucket != .unsorted { Chip(text: "#" + item.bucket.rawValue, color: .secondary) }
                if item.inFlight { Chip(text: "in flight", color: .blue) }
                if store.isToday(item) { Chip(text: "in Today", color: .orange) }
                Spacer()
            }
            if let w = item.when {
                Label(w, systemImage: "calendar").font(.callout)
            }
            if editing {
                TextField("Task", text: $text, axis: .vertical).lineLimit(1...4)
                TextField("Notes", text: $notesText, axis: .vertical).lineLimit(2...8).font(.callout)
                HStack {
                    Spacer()
                    Button("Cancel") { editing = false }
                    Button("Save") { store.edit(item, text: text, notes: notesText); editing = false; dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
                .controlSize(.small)
            } else {
                Text(item.detail)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let n = item.notes, !n.isEmpty {
                    Text(n).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !lineNotes.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(lineNotes, id: \.self) { n in
                        Label(n, systemImage: "note.text").font(.caption).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            if let c = item.created {
                Label("Added " + c.formatted(date: .abbreviated, time: .shortened), systemImage: "plus.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            let secs = store.secondsToday(item.id)
            if secs > 0 {
                Label("\(shortDuration(secs)) focused today", systemImage: "timer").font(.caption).foregroundStyle(.secondary)
            }
            if !isLocal {
                DisclosureGroup("Line in the board file", isExpanded: $showRaw) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.raw).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        if let b = board {
                            Text(b.path.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
                                 + (b.section.map { " (section \($0))" } ?? ""))
                                .font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.caption)
            }
            Divider()
            HStack {
                Button(store.isToday(item) ? "Remove from Today" : "Add to Today") { store.toggleToday(item) }
                Button("Done") { store.complete(item); dismiss() }
                if store.canMove {
                    Menu("Move to") {
                        ForEach(store.config.quadrants.filter { $0.id != item.quadrant }) { q in
                            Button(q.name) { store.move(item, to: q.id); dismiss() }
                        }
                    }
                    .fixedSize()
                }
                Spacer()
                if isLocal && !editing {
                    Button("Edit") { text = item.raw; notesText = item.notes ?? ""; editing = true }
                } else if let b = board, !isLocal {
                    Button("Open board file") { openAtLine(b) }
                        .help("Opens the board file at this task's line")
                }
                Button("Send to Claude") { sendToClaude(); dismiss() }
                    .help("Opens Claude Code with this task filled in: it analyses first and asks before it starts")
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 380)
    }
}

/// Right-click menu of a task, the same in Today and the matrix.
extension TaskDetail {
    /// Open the board file at this task's line (14 Dec 2026): the openAt link from config.json, VS Code by default;
    /// falls back to the file in its default app when the line is gone or the link does not open.
    func openAtLine(_ b: Board) {
        let tpl = store.config.markdown?.openAt ?? "vscode://file{path}:{line}"
        if !tpl.isEmpty, let line = BoardFiles.lineNumber(of: item, in: b) {
            let path = b.path.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? b.path.path
            let link = tpl.replacingOccurrences(of: "{path}", with: path).replacingOccurrences(of: "{line}", with: String(line))
            if let u = URL(string: link), NSWorkspace.shared.urlForApplication(toOpen: u) != nil {
                NSWorkspace.shared.open(u); return
            }
        }
        NSWorkspace.shared.open(b.path)
    }
}

extension TaskDetail {
    /// Open Claude Code on this task (15 Dec 2026), through its claude-cli://open link: the prompt is filled in,
    /// never sent, so nothing happens until you press Enter. Prompt and folder come from "claude" in config.json.
    func sendToClaude() {
        let cfg = store.config.claude
        var path = "", line = ""
        if let b = board, !isLocal {
            path = b.path.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            line = BoardFiles.lineNumber(of: item, in: b).map(String.init) ?? ""
        }
        let prompt = (cfg?.prompt ?? AppConfig.ClaudeConfig.defaultPrompt)
            .replacingOccurrences(of: "{task}", with: isLocal ? item.detail : item.raw)
            .replacingOccurrences(of: "{board}", with: board?.title ?? item.board)
            .replacingOccurrences(of: "{path}", with: path.isEmpty ? "a local task" : path)
            .replacingOccurrences(of: "{line}", with: line.isEmpty ? "?" : line)
        let cwd = ((cfg?.cwd ?? "~") as NSString).expandingTildeInPath
        if cfg?.terminal?.lowercased() == "warp" { openInWarp(prompt: String(prompt.prefix(5000)), cwd: cwd); return }
        // Encode everything but letters, digits and -._~ so "&", "=", "+" and line breaks survive.
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~")).intersection(CharacterSet(charactersIn: Unicode.Scalar(0)..<Unicode.Scalar(128)))
        func enc(_ v: String) -> String { v.addingPercentEncoding(withAllowedCharacters: safe) ?? "" }
        let c = URLComponents(string: "claude-cli://open?cwd=\(enc(cwd))&q=\(enc(String(prompt.prefix(5000))))")
        if let u = c?.url {
            if NSWorkspace.shared.urlForApplication(toOpen: u) != nil { NSWorkspace.shared.open(u) }
            else { store.error = "Claude Code's link handler is not installed: send one message in an interactive claude session once." }
        }
    }
}

extension TaskDetail {
    /// Warp has no link that runs a command, but a tab config does (docs.warp.dev, Tab Configs): write the
    /// prompt to a file, write ~/.warp/tab_configs/focus_board_claude.toml with a pane in cwd that runs
    /// claude with that prompt, then open warp://tab_config/focus_board_claude.
    func openInWarp(prompt: String, cwd: String) {
        let promptFile = AppPaths.folder.appendingPathComponent("claude-prompt.txt")
        let tabs = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".warp/tab_configs")
        func toml(_ v: String) -> String {
            "\"" + v.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let shellPath = "'" + promptFile.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let config = """
        # Written by Focus Board for "Send to Claude"; rewritten on every send.
        name = "Claude: Focus Board task"
        title = "Claude"

        [[panes]]
        id = "claude"
        type = "terminal"
        is_focused = true
        directory = \(toml(cwd))
        commands = [\(toml("claude \"$(cat " + shellPath + ")\""))]

        """
        do {
            AppPaths.ensureFolder()
            try prompt.write(to: promptFile, atomically: true, encoding: .utf8)
            try FileManager.default.createDirectory(at: tabs, withIntermediateDirectories: true)
            try config.write(to: tabs.appendingPathComponent("focus_board_claude.toml"), atomically: true, encoding: .utf8)
        } catch {
            store.error = "Could not prepare the Warp tab: \(error.localizedDescription)"; return
        }
        if let u = URL(string: "warp://tab_config/focus_board_claude"), NSWorkspace.shared.urlForApplication(toOpen: u) != nil {
            NSWorkspace.shared.open(u)
        } else {
            store.error = "Warp is not installed, or does not handle warp:// links."
        }
    }
}

struct TaskMenu: View {
    @EnvironmentObject var store: Store
    let item: TodoItem
    var body: some View {
        Button("Done") { store.complete(item) }
        Button(store.isToday(item) ? "Remove from Today" : "Add to Today") { store.toggleToday(item) }
        if store.canMove {
            Menu("Move to") {
                ForEach(store.config.quadrants.filter { $0.id != item.quadrant }) { q in
                    Button(q.name) { store.move(item, to: q.id) }
                }
            }
        }
    }
}

private struct Chip: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).font(.caption2.weight(.medium))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
    }
}

struct DoneRow: View {
    @EnvironmentObject var store: Store
    let entry: Sidecar.Entry

    var body: some View {
        HStack {
            Button { store.uncomplete(entry) } label: {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green)
            }
            .buttonStyle(.borderless)
            .help("Undo: mark it open again on the board")
            Text(entry.title).strikethrough().foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            if entry.seconds > 0 { Text(shortDuration(entry.seconds)).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// One line to add a task: text, quadrant and (with several boards) board. Return adds it; in the
/// Today tab it also goes into Today.
struct AddBar: View {
    @EnvironmentObject var store: Store
    let boardID: String
    let toToday: Bool
    @State private var text = ""
    @State private var board = ""
    @State private var quadrant = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Image(systemName: "plus.circle.fill").foregroundStyle(.tint)
                TextField(toToday ? "Add a task to Today" : "Add a task", text: $text)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit(add)
            }
            if focused || !text.isEmpty {
                HStack {
                    if store.boards.count > 1 {
                        Picker("Board", selection: $board) {
                            ForEach(store.boards) { Text($0.id).tag($0.id) }
                        }
                        .fixedSize()
                    }
                    Picker("Quadrant", selection: $quadrant) {
                        ForEach(store.config.quadrants) { Text($0.name).tag($0.id) }
                    }
                    .fixedSize()
                    Spacer()
                    Button("Add", action: add).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .controlSize(.small)
                .labelsHidden()
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 12).padding(.bottom, 8)
        .onAppear {
            if board.isEmpty { board = realBoard(boardID) }
            if quadrant.isEmpty { quadrant = store.config.quadrants.first?.id ?? "" }
        }
        .onChange(of: boardID) { _, new in if new != BoardsView.all { board = new } }
    }

    /// "All boards" is a view, not a board: new tasks then go to the first board.
    private func realBoard(_ id: String) -> String {
        id == BoardsView.all ? (store.boards.first?.id ?? "") : id
    }

    private func add() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let q = quadrant.isEmpty ? (store.config.quadrants.first?.id ?? "") : quadrant
        store.add(text: t, quadrant: q, boardID: board.isEmpty ? realBoard(boardID) : board, toToday: toToday)
        text = ""
    }
}

/// Rename and recolour the quadrants; saved to config.json.
struct QuadrantSettings: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var defs: [QuadrantDef] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quadrants").font(.headline)
            Text("Top left, top right, bottom left, bottom right. Names and colours only; tasks keep their quadrant.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach($defs) { $d in
                HStack {
                    Circle().fill(d.swiftColor).frame(width: 12, height: 12)
                    TextField("Name", text: $d.name).frame(width: 160)
                    Picker("", selection: $d.color) {
                        ForEach(QuadrantDef.palette, id: \.0) { Text($0.0).tag($0.0) }
                    }
                    .labelsHidden().fixedSize()
                    TextField("Hint", text: Binding(get: { d.hint ?? "" }, set: { d.hint = $0.isEmpty ? nil : $0 }))
                        .frame(width: 150)
                }
            }
            HStack {
                Button("Classic Eisenhower") {
                    for i in 0..<min(4, defs.count) {
                        let c = QuadrantDef.classic[i]
                        defs[i].name = c.name; defs[i].color = c.color; defs[i].hint = c.hint
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    for d in defs { store.updateQuadrant(d) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 520)
        .onAppear { defs = store.config.quadrants + store.config.folded }
    }
}

/// The menu-bar window does not always shrink when the tab changes size (Today is narrower than the
/// other tabs), which left the Today content floating in a larger see-through window. This sets the
/// window to the content size whenever the size changes or the window opens, keeping its top edge.
struct WindowFit: NSViewRepresentable {
    var size: CGSize

    final class Probe: NSView {
        var size: CGSize = .zero
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self.map { WindowFit.fit($0.window, $0.size) } }
        }
    }

    func makeNSView(context: Context) -> Probe { let p = Probe(); p.size = size; return p }

    func updateNSView(_ p: Probe, context: Context) {
        p.size = size
        DispatchQueue.main.async { WindowFit.fit(p.window, size) }
    }

    static func fit(_ w: NSWindow?, _ size: CGSize) {
        guard let w, size.width > 0 else { return }
        let now = w.contentRect(forFrameRect: w.frame).size
        guard abs(now.width - size.width) > 1 || abs(now.height - size.height) > 1 else { return }
        var f = w.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        f.origin.x = w.frame.midX - f.width / 2
        f.origin.y = w.frame.maxY - f.height
        if let s = w.screen?.visibleFrame { f.origin.x = min(max(f.origin.x, s.minX + 4), s.maxX - f.width - 4) }
        w.setFrame(f, display: true)
    }
}
