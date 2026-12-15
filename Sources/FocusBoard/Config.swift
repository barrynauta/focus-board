import Foundation
import SwiftUI

/// Where Focus Board keeps its files: ~/Library/Application Support/FocusBoard/.
/// FOCUSBOARD_HOME overrides the folder (handy for tests).
enum AppPaths {
    static let folder: URL = {
        if let h = ProcessInfo.processInfo.environment["FOCUSBOARD_HOME"] {
            return URL(fileURLWithPath: NSString(string: h).expandingTildeInPath)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("FocusBoard")
    }()
    static var config: URL { folder.appendingPathComponent("config.json") }
    static var tasks: URL { folder.appendingPathComponent("tasks.json") }
    static var data: URL { folder.appendingPathComponent("data.json") }
    static var plugins: URL { folder.appendingPathComponent("plugins") }
    static func pluginCache(_ name: String) -> URL { folder.appendingPathComponent("plugin-cache/\(name)") }

    static func ensureFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
}

func expand(_ path: String) -> URL { URL(fileURLWithPath: NSString(string: path).expandingTildeInPath) }

/// One quadrant of the matrix: a stable id, a name and a colour, both changeable in the app.
struct QuadrantDef: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var color: String          // a name from QuadrantDef.palette
    var hint: String? = nil    // small grey text next to the name, e.g. "#urgent"

    static let palette: [(String, Color)] = [
        ("red", .red), ("orange", .orange), ("yellow", .yellow), ("green", .green), ("mint", .mint),
        ("teal", .teal), ("cyan", .cyan), ("blue", .blue), ("indigo", .indigo), ("purple", .purple),
        ("pink", .pink), ("brown", .brown), ("gray", .gray),
    ]
    var swiftColor: Color { Self.palette.first { $0.0 == color }?.1 ?? .gray }

    /// Classic Eisenhower: urgent x important.
    static let classic: [QuadrantDef] = [
        .init(id: "do", name: "Do", color: "red", hint: "urgent, important"),
        .init(id: "schedule", name: "Schedule", color: "blue", hint: "important, not urgent"),
        .init(id: "delegate", name: "Delegate", color: "orange", hint: "urgent, not important"),
        .init(id: "delete", name: "Delete", color: "gray", hint: "neither"),
    ]
}

/// ~/Library/Application Support/FocusBoard/config.json. Every field is optional; without the file
/// Focus Board keeps its tasks in tasks.json next to it and shows the classic Eisenhower matrix.
struct AppConfig: Codable {
    /// "local" (default): tasks in tasks.json. "markdown": open checklist lines in markdown files.
    var source: String = "local"
    /// The four quadrants, in grid order: top left, top right, bottom left, bottom right.
    var quadrants: [QuadrantDef] = QuadrantDef.classic
    /// Extra quadrants shown folded under the matrix (markdown source only, e.g. a "Wait" list).
    var folded: [QuadrantDef] = []
    /// Where the app keeps Today, focus time and settings; default data.json in the app folder.
    var dataFile: String? = nil
    /// The bear from Posture Pal bowing at the start and end of a focus period.
    var pal: Bool = false
    /// The Pomodoro timer: Start focus, the focus window, focus time per task, the minutes menu.
    var pomodoro: Bool = true
    /// The tomato in the focus window.
    var tomato: Bool = true
    /// Posture nudges, as in Posture Pal: after so many minutes of active time at the Mac the bear steps in,
    /// bows and reminds you to sit tall. Waits during calls; the interval and snooze are in the gear menu.
    var posture: Bool = false
    /// Who steps in for "pal" and "posture": "bear" (default), "random", the name of a sheet ("panda-bamboo",
    /// "panda-martial-arts", or one of your own in ~/Library/Application Support/Pal/Characters) or a path to
    /// a sheet. Read again at each visit.
    var character: String = "bear"
    var markdown: MarkdownConfig? = nil
    /// "Send to Claude" in a task's details: opens Claude Code with a prompt about the task, filled in but
    /// not sent (you press Enter). Leave out for the defaults.
    var claude: ClaudeConfig? = nil
    /// Scripts in the plugins folder that show a card in the app (see Plugins.swift). Only listed ones run.
    var plugins: [PluginConfig] = []

    struct MarkdownConfig: Codable {
        /// A JSON file {"<board id>": {"path": "...", "title": "...", "section": "..."}, ...}.
        var boards: String
        /// Board ids in the order the picker shows them; others follow alphabetically.
        var order: [String]? = nil
        /// Boards where new lines go at the end of the first block (before the first "## ") instead of under it.
        var appendToFirstBlock: [String]? = nil
        /// Link that opens a board file at a task's line: {path} and {line} are filled in. Default VS Code,
        /// "vscode://file{path}:{line}"; "" opens the file in its default app (no jump).
        var openAt: String? = nil
        /// Which quadrant an item lands in; the first rule that matches wins. A rule has "board" and/or
        /// "tag" (urgent, important, followup, low, or "none" for lines without a tag) and "quadrant".
        var rules: [Rule] = Rule.defaults
    }

    struct ClaudeConfig: Codable {
        /// Folder Claude Code starts in (absolute or ~); default your home folder.
        var cwd: String? = nil
        /// The prompt. {task} is the task's full line, {board} the board title, {path} the board file and
        /// {line} the line number ("" for local tasks). Default: ClaudeConfig.defaultPrompt.
        var prompt: String? = nil
        /// How Claude Code opens: "link" (default; Claude Code's claude-cli:// link, prompt filled in but not
        /// sent, in the terminal of your last claude session) or "warp" (a Warp tab in cwd that starts claude
        /// with the prompt, through a Warp tab config; claude reads the prompt straight away).
        var terminal: String? = nil

        static let defaultPrompt = """
        A task from my to-do board "{board}" ({path}, line {line}):

        {task}

        First analyse it: what is already done, what is left, and how you would do it, in a few lines. \
        Do not start on the task itself until I say yes. When the task is finished, tick it off on its board line.
        """
    }

    struct PluginConfig: Codable, Hashable {
        /// The script's file name in the plugins folder, with or without its extension.
        var name: String
        /// How often to run it, in minutes (default 60, at least 1).
        var everyMinutes: Double? = nil
        /// Where the card shows: "today" (top of the Today tab, the only place so far).
        var place: String? = nil
        /// Where to download the script from when it is not in the plugins folder yet (once, never updated).
        /// Pin it to a commit, not a branch, so it cannot change under you.
        var url: String? = nil
        /// SHA-256 of the file at `url`, in hex. Required for a download: a file that does not match is not installed.
        var sha256: String? = nil
        /// Passed to the script as environment variables FOCUSBOARD_OPTION_<NAME IN CAPITALS>.
        var options: [String: String]? = nil
    }

    struct Rule: Codable {
        var board: String? = nil
        var tag: String? = nil
        var quadrant: String

        static let defaults: [Rule] = [
            .init(tag: "urgent", quadrant: "do"), .init(tag: "important", quadrant: "schedule"),
            .init(tag: "followup", quadrant: "delegate"), .init(tag: "low", quadrant: "delete"),
            .init(tag: "none", quadrant: "delete"),
        ]
    }

    init() {}
    // tolerant decoding: a missing field keeps its default
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppConfig()
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? d.source
        quadrants = try c.decodeIfPresent([QuadrantDef].self, forKey: .quadrants) ?? d.quadrants
        if quadrants.count != 4 { quadrants = d.quadrants }
        folded = try c.decodeIfPresent([QuadrantDef].self, forKey: .folded) ?? []
        dataFile = try c.decodeIfPresent(String.self, forKey: .dataFile)
        pal = try c.decodeIfPresent(Bool.self, forKey: .pal) ?? false
        markdown = try c.decodeIfPresent(MarkdownConfig.self, forKey: .markdown)
        pomodoro = try c.decodeIfPresent(Bool.self, forKey: .pomodoro) ?? true
        tomato = try c.decodeIfPresent(Bool.self, forKey: .tomato) ?? true
        posture = try c.decodeIfPresent(Bool.self, forKey: .posture) ?? false
        character = try c.decodeIfPresent(String.self, forKey: .character) ?? "bear"
        plugins = (try? c.decodeIfPresent([PluginConfig].self, forKey: .plugins)) ?? []
    }

    static func load() -> AppConfig {
        guard let d = try? Data(contentsOf: AppPaths.config) else { return AppConfig() }
        return (try? JSONDecoder().decode(AppConfig.self, from: d)) ?? AppConfig()
    }

    /// Why config.json cannot be used, if it exists but does not decode (a typo after a hand edit).
    /// The app then runs on its defaults and refuses to save, so the file is never replaced by them.
    static func problem() -> String? {
        guard let d = try? Data(contentsOf: AppPaths.config) else { return nil }
        do { _ = try JSONDecoder().decode(AppConfig.self, from: d); return nil } catch {
            return "config.json could not be read, so Focus Board runs on its defaults and will not write over it. "
                + "Fix the file (or remove it) and restart. Details: \(error)"
        }
    }

    struct SaveError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Writes config.json; throws instead of failing silently, and never overwrites a file it cannot read.
    func save() throws {
        if let p = AppConfig.problem() { throw SaveError(message: p) }
        AppPaths.ensureFolder()
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(self).write(to: AppPaths.config, options: .atomic)
    }

    var usesMarkdown: Bool { source == "markdown" && markdown != nil }
    var dataURL: URL { dataFile.map(expand) ?? AppPaths.data }
    var allQuadrants: [QuadrantDef] { quadrants + folded }
}
