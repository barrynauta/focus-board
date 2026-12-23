import Foundation
import SwiftUI

/// The four tags of a markdown board (#urgent #important #followup #low), plus lines without a tag.
enum Bucket: String, CaseIterable, Codable {
    case urgent, important, followup, low, unsorted

    var label: String {
        switch self {
        case .urgent: "Urgent"
        case .important: "Important"
        case .followup: "Follow-up"
        case .low: "Low priority"
        case .unsorted: "Untagged"
        }
    }

    var color: Color {
        switch self {
        case .urgent: .red
        case .important: .purple
        case .followup: .orange
        case .low: .gray
        case .unsorted: .secondary
        }
    }
}

struct Board: Identifiable, Hashable {
    let id: String      // key in the boards file, e.g. "work"
    let title: String
    let path: URL
    let section: String?
}

/// One open task: a checklist line on a markdown board, or a task in tasks.json.
struct TodoItem: Identifiable, Hashable {
    let board: String
    let raw: String          // markdown: the full line as it is in the file; local: the task text
    let title: String        // short headline for the list
    let detail: String       // the cleaned full text
    let when: String?        // leading date or "This week", "Someday"
    var bucket: Bucket       // markdown tag; .unsorted for local tasks
    let inFlight: Bool       // [~]
    var quadrant: String = ""
    var notes: String? = nil
    var created: Date? = nil
    var occurrence = 1       // 2, 3, ... when the same line appears more than once on the board
    var localID: String? = nil

    /// Stable while the line is unchanged; the data file stores this.
    var id: String {
        if let l = localID { return board + "|" + l }
        return board + "|" + raw.trimmingCharacters(in: .whitespaces) + (occurrence > 1 ? "#\(occurrence)" : "")
    }
}

extension TodoItem {
    /// Due date for sorting (14 Dec 2026): from the leading date ("Mon 14 Dec", "Mon 4 Jan 2027", "Today",
    /// "This week", ...) or else a "(due 2026-12-24)" on the line. A date without a year takes the year in which
    /// the weekday fits, nearest to today. "Someday" and lines without a date give nil.
    var dueDate: Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        if let w = when {
            switch w {
            case "Today": return today
            case "Tomorrow": return cal.date(byAdding: .day, value: 1, to: today)
            case "This week", "Next week":
                let end = cal.dateInterval(of: .weekOfYear, for: today)?.end ?? today
                return cal.date(byAdding: .day, value: w == "This week" ? -1 : 6, to: end)
            case "Someday": return nil
            default:
                let parts = w.split(separator: " ").map(String.init)   // ["Mon", "14", "Dec", "2027"?]
                if parts.count >= 3, let d = Int(parts[1]) {
                    let fmt = DateFormatter(); fmt.locale = Locale(identifier: "en_US_POSIX")
                    fmt.dateFormat = "d MMM yyyy"
                    if parts.count >= 4, let y = Int(parts[3]) { return fmt.date(from: "\(d) \(parts[2]) \(y)") }
                    let year = cal.component(.year, from: today)
                    let cands = [year - 1, year, year + 1].compactMap { fmt.date(from: "\(d) \(parts[2]) \($0)") }
                    let wd = String(parts[0].prefix(3))
                    fmt.dateFormat = "EEE"
                    let fitting = cands.filter { fmt.string(from: $0) == wd }
                    return (fitting.isEmpty ? cands : fitting).min { abs($0.timeIntervalSince(today)) < abs($1.timeIntervalSince(today)) }
                }
            }
        }
        if let r = raw.range(of: #"\(due (\d{4}-\d{2}-\d{2})"#, options: .regularExpression) {
            let s = raw[r].dropFirst(5)
            let fmt = DateFormatter(); fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.dateFormat = "yyyy-MM-dd"
            return fmt.date(from: String(s.prefix(10)))
        }
        return nil
    }
}

/// Order inside a quadrant: in flight first, then by due date (earliest, so overdue, on top), then the
/// undated ones in file order.
func sortedByDue(_ items: [TodoItem]) -> [TodoItem] {
    items.enumerated().sorted { a, b in
        if a.element.inFlight != b.element.inFlight { return a.element.inFlight }
        switch (a.element.dueDate, b.element.dueDate) {
        case let (x?, y?): return x != y ? x < y : a.offset < b.offset
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.offset < b.offset
        }
    }.map(\.element)
}

enum BoardError: LocalizedError {
    case changed, cannotMove, readOnly
    var errorDescription: String? {
        switch self {
        case .readOnly: "The boards are read only in Focus Board (\"readOnly\" in config.json): Quadrant changes them now. Make the change in Quadrant."
        case .changed: "The line changed in the board file since it was read (edited elsewhere). Reload and try again."
        case .cannotMove: "This task cannot go to that quadrant: no tag puts it there (a board rule in config.json decides where this board's tasks go)."
        }
    }
}

/// Reads and writes markdown boards: open "- [ ]" lines, tags #urgent #important #followup #low.
/// The boards are listed in the JSON file named by config.json ("markdown.boards").
enum BoardFiles {
    /// Set from config.json "markdown.readOnly" (23 Dec 2026): Quadrant writes the boards, Focus Board only reads.
    nonisolated(unsafe) static var readOnly = false

    /// Every write to a board file goes through here first.
    static func checkWritable() throws { if readOnly { throw BoardError.readOnly } }

    private static let itemRE = try! NSRegularExpression(pattern: #"^\s*[-*]\s*\[( |x|X|~)\]\s+(.*\S)\s*$"#)
    private static let headingRE = try! NSRegularExpression(pattern: #"^(#{1,6})\s+(.*\S)\s*$"#)
    private static let tagRE = try! NSRegularExpression(pattern: #"#(urgent|important|follow[-_]?up|low)\b"#, options: .caseInsensitive)
    private static let whenRE = try! NSRegularExpression(
        pattern: #"^((?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*\.? \d{1,2} [A-Z][a-z]{2}(?: \d{4})?|This week|Next week|Someday|Today|Tomorrow)(?: \([^)]*\))?\s*:\s*"#)

    static func loadBoards(from configURL: URL, order preferredOrder: [String]) -> [Board] {
        guard let data = try? Data(contentsOf: configURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return [] }
        let keys = json.keys.sorted { a, b in
            let ia = preferredOrder.firstIndex(of: a) ?? 99, ib = preferredOrder.firstIndex(of: b) ?? 99
            return ia == ib ? a < b : ia < ib
        }
        return keys.compactMap { key in
            guard let cfg = json[key], let path = cfg["path"] as? String else { return nil }
            return Board(id: key, title: cfg["title"] as? String ?? key,
                         path: URL(fileURLWithPath: NSString(string: path).expandingTildeInPath),
                         section: cfg["section"] as? String)
        }
    }

    /// Open items ([ ] and [~]) of a board, in file order.
    static func items(of board: Board) -> [TodoItem] {
        guard let text = try? String(contentsOf: board.path, encoding: .utf8) else { return [] }
        var out: [TodoItem] = []
        var inSection = board.section == nil
        var sectionLevel: Int?
        for line in text.components(separatedBy: "\n") {
            let l = line.hasSuffix("\r") ? String(line.dropLast()) : line
            if let h = match(headingRE, l) {
                if let section = board.section {
                    let level = h[1].count
                    if h[2].lowercased().contains(section.lowercased()) {
                        inSection = true; sectionLevel = level
                    } else if inSection, let sl = sectionLevel, level <= sl {
                        inSection = false
                    }
                }
                continue
            }
            guard inSection, let m = match(itemRE, l), m[1].lowercased() != "x" else { continue }
            var it = makeItem(board: board.id, raw: l, mark: m[1], body: m[2])
            it.occurrence = out.filter { $0.raw == l }.count + 1
            out.append(it)
        }
        return out
    }

    /// Tick an item off in its file: [ ] or [~] becomes [x] and "(done 7 Dec 2026)" is appended.
    /// Re-reads the file first and touches only that one line.
    @discardableResult
    static func complete(_ item: TodoItem, in board: Board, on date: Date = Date()) throws -> String {
        try checkWritable()
        let text = try String(contentsOf: board.path, encoding: .utf8)
        var lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { ($0.hasSuffix("\r") ? String($0.dropLast()) : $0) == item.raw }) else {
            throw BoardError.changed
        }
        let cr = lines[i].hasSuffix("\r") ? "\r" : ""
        var line = item.raw
        if let r = line.range(of: "[ ]") ?? line.range(of: "[~]") {
            line.replaceSubrange(r, with: "[x]")
        }
        let done = line + " (done \(doneDate(date)))"
        lines[i] = done + cr
        try lines.joined(separator: "\n").write(to: board.path, atomically: true, encoding: .utf8)
        return done
    }

    /// 1-based line number of an item in its board file, or nil when the line is gone.
    static func lineNumber(of item: TodoItem, in board: Board) -> Int? {
        guard let text = try? String(contentsOf: board.path, encoding: .utf8) else { return nil }
        var seen = 0
        for (i, l) in text.components(separatedBy: "\n").enumerated() {
            if (l.hasSuffix("\r") ? String(l.dropLast()) : l) == item.raw {
                seen += 1
                if seen == max(item.occurrence, 1) { return i + 1 }
            }
        }
        return nil
    }

    /// "Tue 15 Dec", with the year when it is not this year: the leading-date style of the boards.
    static func whenText(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        let cal = Calendar.current
        f.dateFormat = cal.component(.year, from: d) == cal.component(.year, from: Date()) ? "EEE d MMM" : "EEE d MMM yyyy"
        return f.string(from: d)
    }

    private static let leadRE = try! NSRegularExpression(pattern:
        #"^(\s*- \[[ ~]\] )((?:Mon|Tue|Wed|Thu|Fri|Sat|Sun)[a-z]*\.? \d{1,2} [A-Z][a-z]{2}(?: \d{4})?|This week|Next week|Someday|Today|Tomorrow)"#)
    private static let dueRE = try! NSRegularExpression(pattern: #"\(due \d{4}-\d{2}-\d{2}"#)

    /// Give an item a new due date in its file (14 Dec 2026): the leading date is replaced ("Mon 14 Dec: ..."
    /// becomes "Tue 15 Dec: ...") or put in front, and a "(due 2026-12-14" on the line follows. One line only.
    @discardableResult
    static func redate(_ item: TodoItem, to day: Date, in board: Board) throws -> String {
        try checkWritable()
        let text = try String(contentsOf: board.path, encoding: .utf8)
        var lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { ($0.hasSuffix("\r") ? String($0.dropLast()) : $0) == item.raw }) else {
            throw BoardError.changed
        }
        let cr = lines[i].hasSuffix("\r") ? "\r" : ""
        var line = item.raw
        let w = whenText(day)
        var ns = NSRange(line.startIndex..., in: line)
        if let m = leadRE.firstMatch(in: line, range: ns), let r = Range(m.range(at: 2), in: line) {
            line.replaceSubrange(r, with: w)
        } else if let r = line.range(of: #"^\s*- \[[ ~]\] "#, options: .regularExpression) {
            line.insert(contentsOf: w + ": ", at: r.upperBound)
        }
        let iso = DateFormatter(); iso.locale = Locale(identifier: "en_US_POSIX"); iso.dateFormat = "yyyy-MM-dd"
        ns = NSRange(line.startIndex..., in: line)
        line = dueRE.stringByReplacingMatches(in: line, range: ns, withTemplate: "(due \(iso.string(from: day))")
        lines[i] = line + cr
        try lines.joined(separator: "\n").write(to: board.path, atomically: true, encoding: .utf8)
        return line
    }

    /// Give an item another priority tag in its file: the #urgent/#important/#followup/#low on the line is
    /// replaced (or the tag is appended when the line has none). Re-reads the file and touches only that line.
    @discardableResult
    static func retag(_ item: TodoItem, to tag: Bucket, in board: Board) throws -> String {
        try checkWritable()
        let text = try String(contentsOf: board.path, encoding: .utf8)
        var lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { ($0.hasSuffix("\r") ? String($0.dropLast()) : $0) == item.raw }) else {
            throw BoardError.changed
        }
        let cr = lines[i].hasSuffix("\r") ? "\r" : ""
        let raw = item.raw
        let ns = NSRange(raw.startIndex..., in: raw)
        let line: String
        if tagRE.firstMatch(in: raw, range: ns) != nil {
            line = tagRE.stringByReplacingMatches(in: raw, range: ns, withTemplate: "#\(tag.rawValue)")
        } else {
            line = raw + " #\(tag.rawValue)"
        }
        lines[i] = line + cr
        try lines.joined(separator: "\n").write(to: board.path, atomically: true, encoding: .utf8)
        return line
    }

    /// Add a new open line "- [ ] text (added 7 Dec 2026 via app) #tag": at the end of the first block
    /// (before the first "## ") when firstBlock, else at the top of the board's section or under its
    /// first "## " heading, else at the end. Returns the line.
    static func add(text: String, tag: Bucket, to board: Board, firstBlock: Bool, on date: Date = Date()) throws -> String {
        try checkWritable()
        let body = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let content = (try? String(contentsOf: board.path, encoding: .utf8)) ?? ""
        let line = "- [ ] \(body) (added \(doneDate(date)) via app) #\(tag == .unsorted ? "followup" : tag.rawValue) "
            + blockId(date, notIn: board)
        var lines = content.components(separatedBy: "\n")
        var at: Int?
        if firstBlock {
            if let h = lines.firstIndex(where: { $0.hasPrefix("## ") }) {
                var i = h
                while i > 0 && lines[i - 1].trimmingCharacters(in: .whitespaces).isEmpty { i -= 1 }
                lines.insert(line, at: i)
                if i == h { lines.insert("", at: i + 1) }
                try lines.joined(separator: "\n").write(to: board.path, atomically: true, encoding: .utf8)
                return line
            }
        } else {
            for (i, l) in lines.enumerated() {
                guard let h = match(headingRE, l) else { continue }
                if let section = board.section, h[2].lowercased().contains(section.lowercased()) { at = i + 1; break }
                if board.section == nil && h[1].count == 2 { at = i + 1; break }
            }
        }
        if let at { lines.insert(line, at: at) } else {
            if lines.last == "" { lines.insert(line, at: lines.count - 1) } else { lines.append(line) }
        }
        try lines.joined(separator: "\n").write(to: board.path, atomically: true, encoding: .utf8)
        return line
    }

    /// A block id "^t-20261223-a1b2" (date added, four random characters) that the board and its
    /// TODO-done.md shadow do not use yet: every todo line carries one (kb-write todo_ids.py).
    static func blockId(_ date: Date, notIn board: Board) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd"
        let shadow = board.path.deletingPathExtension().path + "-done.md"
        let used = [board.path.path, shadow].compactMap { try? String(contentsOfFile: $0, encoding: .utf8) }.joined()
        let chars = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        while true {
            let id = "^t-\(f.string(from: date))-" + String((0..<4).map { _ in chars.randomElement()! })
            if !used.contains(id) { return id }
        }
    }

    /// Undo a tick: the line that reads `done` gets its original text back.
    static func uncomplete(original: String, done: String, in board: Board) throws {
        try checkWritable()
        let text = try String(contentsOf: board.path, encoding: .utf8)
        var lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { ($0.hasSuffix("\r") ? String($0.dropLast()) : $0) == done }) else {
            throw BoardError.changed
        }
        lines[i] = original + (lines[i].hasSuffix("\r") ? "\r" : "")
        try lines.joined(separator: "\n").write(to: board.path, atomically: true, encoding: .utf8)
    }

    /// The line `complete` writes for an original line on a given day.
    static func doneLine(for original: String, on date: Date) -> String {
        var line = original
        if let r = line.range(of: "[ ]") ?? line.range(of: "[~]") { line.replaceSubrange(r, with: "[x]") }
        return line + " (done \(doneDate(date)))"
    }

    static func doneDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d MMM yyyy"
        return f.string(from: date)
    }

    // MARK: text helpers

    private static func makeItem(board: String, raw: String, mark: String, body: String) -> TodoItem {
        var bucket = Bucket.unsorted
        if let t = match(tagRE, body) {
            let tag = t[1].lowercased()
            bucket = tag.hasPrefix("follow") ? .followup : Bucket(rawValue: tag) ?? .unsorted
        }
        var text = clean(body)
        var when: String?
        if let w = match(whenRE, text) {
            when = w[1]
            text = String(text.dropFirst(w[0].count))
        }
        return TodoItem(board: board, raw: raw, title: headline(body: body, cleaned: text), detail: text,
                        when: when, bucket: bucket, inFlight: mark == "~")
    }

    /// Same idea as quadrant.clean: drop tags and markdown decoration, one line.
    static func clean(_ s: String) -> String {
        var t = tagRE.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        t = t.replacingOccurrences(of: #"\[\[([^\]|]+)(?:\|[^\]]+)?\]\]"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"~~([^~]+)~~"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "").replacingOccurrences(of: "*", with: "")
        t = t.replacingOccurrences(of: #"\s*\^t-\d{8}-[0-9a-z]{4}\b"#, with: "", options: .regularExpression)
        // bookkeeping parentheticals the boards append
        t = t.replacingOccurrences(of: #"\s*\((?:added|due|dated|undated|moved|done)[^)]*\)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// The bold part if the line has one, else the lead up to a parenthesis or sentence end.
    static func headline(body: String, cleaned: String) -> String {
        if let r = body.range(of: #"\*\*([^*]{4,})\*\*"#, options: .regularExpression) {
            return clean(String(body[r]))
        }
        let ns = cleaned as NSString
        for pattern in [#"^(.{12,}?)\s*[(\[]"#, #"^(.{12,}?[.?!])(?:\s|$)"#] {
            if let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: cleaned, range: NSRange(location: 0, length: ns.length)),
               let r = Range(m.range(at: 1), in: cleaned) {
                let lead = String(cleaned[r])
                if lead.count <= 110 { return lead }
            }
        }
        return cleaned.count > 110 ? String(cleaned.prefix(107)) + "..." : cleaned
    }

    private static func match(_ re: NSRegularExpression, _ s: String) -> [String]? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
        }
    }
}
