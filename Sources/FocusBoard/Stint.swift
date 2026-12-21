import AppKit
import Foundation

/// The focus timer is the separate Stint app (since 21 Dec 2026). Focus Board starts and stops it with
/// stint:// links and reads its status file to show the running timer; see CONTRACT.md (v1) in Stint's
/// repository. Nothing of Stint's code is needed here: the contract is the whole interface.
struct StintStatus: Decodable, Equatable {
    enum State: String, Decodable { case idle, running, paused, waiting, finished }

    var version: Int?
    var state: State
    var task: String?
    var from: String?
    var phase: String?
    var started: Date?
    var ends: Date?
    var remaining: Int?
    var until: Date?

    var isActive: Bool { state == .running || state == .paused || state == .waiting }
    /// Started by Focus Board (a timer from another app is shown, but its time is not logged here).
    var isOurs: Bool { from == StintLink.caller }
    var isFocus: Bool { phase == "focus" }

    func secondsLeft(at now: Date = Date()) -> Int {
        switch state {
        case .running: return max(0, Int((ends ?? now).timeIntervalSince(now).rounded(.up)))
        case .paused: return remaining ?? 0
        default: return 0
        }
    }

    var phaseLabel: String { phase == "shortBreak" ? "Short break" : phase == "longBreak" ? "Long break" : "Focus" }
}

@MainActor
enum StintLink {
    nonisolated static let bundleID = "io.github.barrynauta.stint"
    nonisolated static let caller = "focus-board"

    /// ~/Library/Application Support/Stint/status.json; STINT_HOME moves the folder, as in Stint.
    static var statusURL: URL {
        if let h = ProcessInfo.processInfo.environment["STINT_HOME"] {
            return expand(h).appendingPathComponent("status.json")
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Stint/status.json")
    }

    private static var installedCache: (Bool, Date)?

    /// Stint is installed (looked up at most every 30 seconds, so a fresh install shows up soon).
    static var installed: Bool {
        if let (v, at) = installedCache, Date().timeIntervalSince(at) < 30 { return v }
        let v = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
        installedCache = (v, Date())
        return v
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            let f = ISO8601DateFormatter()
            if let date = f.date(from: s) { return date }
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = f.date(from: s) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: s))
        }
        return d
    }()

    /// The timer as Stint wrote it; nil when there is no (readable) status file.
    static func read() -> StintStatus? {
        guard let d = try? Data(contentsOf: statusURL) else { return nil }
        return try? decoder.decode(StintStatus.self, from: d)
    }

    /// Pomodoro cycle on a task; the lengths are Stint's own settings.
    static func start(task: String) { send("start", ["task": task, "from": caller]) }

    /// One focus period that ends at a set time (a planned block).
    static func start(task: String, until: Date) {
        let f = ISO8601DateFormatter()
        send("start", ["task": task, "until": f.string(from: until), "from": caller])
    }

    static func stop() { send("stop") }
    static func pause() { send("pause") }
    static func resume() { send("resume") }
    static func retitle(_ task: String) { send("task", ["task": task]) }

    private static func send(_ command: String, _ query: [String: String] = [:]) {
        var c = URLComponents()
        c.scheme = "stint"
        c.host = command
        if !query.isEmpty { c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = c.url else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.open(url, configuration: config)
    }
}
