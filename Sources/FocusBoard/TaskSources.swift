import Foundation

/// Where the tasks live. The app talks only to this; config.json picks the implementation.
protocol TaskSource {
    func loadBoards() -> [Board]
    func items(of board: Board) -> [TodoItem]
    /// Tick a task off. Returns what undo needs (stored in the done entry).
    func complete(_ item: TodoItem, in board: Board) throws -> String
    func uncomplete(_ entry: Sidecar.Entry, in board: Board) throws
    /// Add a task. Returns the new item's id.
    func add(text: String, quadrant: String, to board: Board) throws -> String
    /// Move a task to another quadrant; false when the source cannot (markdown keeps its tags).
    var canMove: Bool { get }
    func move(_ item: TodoItem, to quadrant: String, in board: Board) throws
    /// Give a task a new due date (delay, reschedule). Markdown writes it on the line; others keep it in the plan only.
    func setDue(_ item: TodoItem, to day: Date, in board: Board) throws
}

extension TaskSource {
    func setDue(_ item: TodoItem, to day: Date, in board: Board) throws {}
}

// MARK: - Local: tasks.json in the app folder

struct LocalTask: Codable {
    var id: String
    var text: String
    var notes: String? = nil
    var quadrant: String
    var created: Date
    var done: Date? = nil
}

struct LocalSource: TaskSource {
    let url: URL
    let fallbackQuadrant: String
    static let boardID = "tasks"

    func loadBoards() -> [Board] {
        [Board(id: Self.boardID, title: "Tasks", path: url, section: nil)]
    }

    private func read() -> [LocalTask] {
        guard let d = try? Data(contentsOf: url) else { return [] }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([LocalTask].self, from: d)) ?? []
    }

    private func write(_ tasks: [LocalTask]) throws {
        AppPaths.ensureFolder()
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(tasks).write(to: url, options: .atomic)
    }

    func items(of board: Board) -> [TodoItem] {
        read().filter { $0.done == nil }.map { t in
            let clean = t.text.split(whereSeparator: \.isNewline).joined(separator: " ")
            var it = TodoItem(board: board.id, raw: t.text, title: BoardFiles.headline(body: clean, cleaned: clean),
                              detail: t.text, when: nil, bucket: .unsorted, inFlight: false)
            it.quadrant = t.quadrant.isEmpty ? fallbackQuadrant : t.quadrant
            it.notes = t.notes
            it.created = t.created
            it.localID = t.id
            return it
        }
    }

    func complete(_ item: TodoItem, in board: Board) throws -> String {
        var tasks = read()
        guard let i = tasks.firstIndex(where: { $0.id == item.localID }) else { throw BoardError.changed }
        tasks[i].done = Date()
        try write(tasks)
        return tasks[i].id
    }

    func uncomplete(_ entry: Sidecar.Entry, in board: Board) throws {
        var tasks = read()
        let id = entry.doneRaw ?? String(entry.key.dropFirst(board.id.count + 1))
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { throw BoardError.changed }
        tasks[i].done = nil
        try write(tasks)
    }

    func add(text: String, quadrant: String, to board: Board) throws -> String {
        var tasks = read()
        let t = LocalTask(id: UUID().uuidString, text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                          quadrant: quadrant, created: Date())
        tasks.append(t)
        try write(tasks)
        return board.id + "|" + t.id
    }

    var canMove: Bool { true }

    func move(_ item: TodoItem, to quadrant: String, in board: Board) throws {
        var tasks = read()
        guard let i = tasks.firstIndex(where: { $0.id == item.localID }) else { throw BoardError.changed }
        tasks[i].quadrant = quadrant
        try write(tasks)
    }

    /// Change the text or notes of a task.
    func edit(_ item: TodoItem, text: String, notes: String?) throws {
        var tasks = read()
        guard let i = tasks.firstIndex(where: { $0.id == item.localID }) else { throw BoardError.changed }
        tasks[i].text = text
        tasks[i].notes = (notes?.isEmpty ?? true) ? nil : notes
        try write(tasks)
    }
}

// MARK: - Markdown boards

struct MarkdownSource: TaskSource {
    let config: AppConfig.MarkdownConfig
    let fallbackQuadrant: String

    func loadBoards() -> [Board] {
        BoardFiles.loadBoards(from: expand(config.boards), order: config.order ?? [])
    }

    func quadrant(for it: TodoItem) -> String {
        let tag = it.bucket == .unsorted ? "none" : it.bucket.rawValue
        for r in config.rules {
            if let b = r.board, b != it.board { continue }
            if let t = r.tag, t != tag { continue }
            return r.quadrant
        }
        return fallbackQuadrant
    }

    func items(of board: Board) -> [TodoItem] {
        BoardFiles.items(of: board).map { var it = $0; it.quadrant = quadrant(for: it); return it }
    }

    func complete(_ item: TodoItem, in board: Board) throws -> String {
        try BoardFiles.complete(item, in: board)
    }

    func uncomplete(_ e: Sidecar.Entry, in board: Board) throws {
        // entries from before undo existed: rebuild the lines from the key
        let raw = e.raw ?? String(e.key.dropFirst(board.id.count + 1)).replacingOccurrences(of: #"#\d+$"#, with: "", options: .regularExpression)
        let done = e.doneRaw ?? BoardFiles.doneLine(for: raw, on: e.start)
        try BoardFiles.uncomplete(original: raw, done: done, in: board)
    }

    func add(text: String, quadrant: String, to board: Board) throws -> String {
        // the tag of the first rule that sends a tag to this quadrant
        let tagName = config.rules.first { $0.quadrant == quadrant && $0.board == nil && $0.tag != nil && $0.tag != "none" }?.tag
        let tag = tagName.flatMap { Bucket(rawValue: $0) } ?? .followup
        let line = try BoardFiles.add(text: text, tag: tag, to: board,
                                      firstBlock: (config.appendToFirstBlock ?? []).contains(board.id))
        return items(of: board).first { $0.raw == line }?.id ?? ""
    }

    func setDue(_ item: TodoItem, to day: Date, in board: Board) throws {
        try BoardFiles.redate(item, to: day, in: board)
    }

    // Moving = changing the line's priority tag (14 Dec 2026). The target quadrant must be reachable by a tag
    // rule for this board; a board rule (e.g. everything of "personal" in one list) wins over the tag, so such
    // a move is refused instead of silently doing nothing.
    var canMove: Bool { true }
    func move(_ item: TodoItem, to quadrant: String, in board: Board) throws {
        let tagName = config.rules.first {
            $0.quadrant == quadrant && ($0.board == nil || $0.board == board.id) && $0.tag != nil && $0.tag != "none"
        }?.tag
        guard let tag = tagName.flatMap({ Bucket(rawValue: $0) }) else { throw BoardError.cannotMove }
        var probe = item; probe.bucket = tag
        guard self.quadrant(for: probe) == quadrant else { throw BoardError.cannotMove }
        try BoardFiles.retag(item, to: tag, in: board)
    }
}
