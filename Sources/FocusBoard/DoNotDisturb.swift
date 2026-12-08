import Foundation

/// Do Not Disturb while the focus timer is open. macOS has no public API to switch a Focus, so Focus Board
/// runs two shortcuts from the Shortcuts app that you make once: "Focus Board DND on" (action Set Focus:
/// turn Do Not Disturb on until turned off) and "Focus Board DND off" (Set Focus: turn Do Not Disturb off).
@MainActor
enum DoNotDisturb {
    static let onName = "Focus Board DND on"
    static let offName = "Focus Board DND off"
    private(set) static var isOn = false
    /// The names as they are in Shortcuts (matched without regard to capitals).
    private static var onActual = onName, offActual = offName
    private static var cachedAvailable: Bool?
    private static var checkedAt = Date.distantPast

    /// Both shortcuts exist (looked up at most every 20 seconds, so new shortcuts show up soon).
    static func available(refresh: Bool = false) -> Bool {
        if let c = cachedAvailable, !refresh, Date().timeIntervalSince(checkedAt) < 20 { return c }
        let names = run(["list"]).split(separator: "\n").map { String($0) }
        let on = names.first { $0.lowercased() == onName.lowercased() }
        let off = names.first { $0.lowercased() == offName.lowercased() }
        if let on { onActual = on }
        if let off { offActual = off }
        let ok = on != nil && off != nil
        cachedAvailable = ok
        checkedAt = Date()
        return ok
    }

    /// At quit: switch off and wait for it, so Do Not Disturb is not left on.
    static func turnOffNow() {
        guard isOn else { return }
        isOn = false
        _ = run(["run", offActual])
    }

    static func turnOn() {
        guard !isOn, available() else { return }
        isOn = true
        runDetached(onActual)
    }

    static func turnOff() {
        guard isOn else { return }
        isOn = false
        runDetached(offActual)
    }

    private static func runDetached(_ name: String) {
        DispatchQueue.global(qos: .userInitiated).async { _ = run(["run", name]) }
    }

    nonisolated private static func run(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
}
