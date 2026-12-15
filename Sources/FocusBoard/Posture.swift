import AppKit
import Pal
import CoreAudio
import CoreGraphics
import CoreMediaIO

/// Posture nudges, from Posture Pal (same author, MIT), on when config.json has "posture": true.
/// Counts active minutes at the Mac and lets the bear step in when the interval is reached. Locking the
/// screen, sleeping or being idle for two minutes starts the count again; any visit of the bear (also the
/// bows of a focus period) does too. During a call (camera or microphone in use) it waits until the call ends.
@MainActor
final class Posture: ObservableObject {
    static let shared = Posture()

    @Published var intervalMinutes: Int {
        didSet { UserDefaults.standard.set(intervalMinutes, forKey: "postureMinutes"); activeSeconds = 0 }
    }
    @Published private(set) var activeSeconds: TimeInterval = 0
    @Published private(set) var snoozedUntil: Date?
    @Published private(set) var waitingForCall = false
    private(set) var on = false

    private var screenLocked = false
    private var timer: Timer?
    private let tick: TimeInterval = 5
    private let idleReset: TimeInterval = 120

    init() {
        let saved = UserDefaults.standard.integer(forKey: "postureMinutes")
        intervalMinutes = saved > 0 ? saved : 20
    }

    var isSnoozed: Bool { snoozedUntil.map { $0 > Date() } ?? false }

    var statusLine: String {
        if let until = snoozedUntil, until > Date() {
            let sameDay = Calendar.current.isDateInToday(until)
            return "Posture: snoozed until " + until.formatted(date: sameDay ? .omitted : .abbreviated, time: .shortened)
        }
        if waitingForCall { return "Posture: waiting for your call to end" }
        let left = max(0, Double(intervalMinutes * 60) - activeSeconds)
        return "Posture: next nudge in \(Int((left / 60).rounded(.up))) min"
    }

    func start() {
        guard !on else { return }
        on = true
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Posture.shared.screenLocked = true; Posture.shared.activeSeconds = 0 }
        }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Posture.shared.screenLocked = false }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Posture.shared.activeSeconds = 0 }
        }
        timer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { _ in
            MainActor.assumeIsolated { Posture.shared.step() }
        }
    }

    private func step() {
        if let until = snoozedUntil {
            if until > Date() { return }
            snoozedUntil = nil
            activeSeconds = 0
        }
        if screenLocked { return }
        // the bear is on screen (a nudge, or a bow at the start or end of a focus period): count from there
        if PalPresenter.shared.isShowing { activeSeconds = 0; return }
        if Activity.idleSeconds() >= idleReset {
            activeSeconds = 0
            waitingForCall = false
            return
        }
        activeSeconds += tick
        guard activeSeconds >= Double(intervalMinutes * 60) else { return }
        if MediaUse.cameraOrMicInUse() { waitingForCall = true; return }
        waitingForCall = false
        showNow()
    }

    func showNow() {
        activeSeconds = 0
        PalPresenter.shared.show(line: PalModel.postureLines.randomElement()!)
    }

    func snooze(hours: Double) { snoozedUntil = Date().addingTimeInterval(hours * 3600); waitingForCall = false }

    func snoozeUntilTomorrow() {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date()))!
        snoozedUntil = cal.date(byAdding: .hour, value: 7, to: tomorrow)
        waitingForCall = false
    }

    func resume() { snoozedUntil = nil; activeSeconds = 0 }
}

enum Activity {
    /// Seconds since the last keyboard, mouse or trackpad event.
    static func idleSeconds() -> Double {
        guard let any = CGEventType(rawValue: UInt32.max) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }
}

/// Whether any app is using a camera or a microphone right now (a call is going on).
/// Reads only the "running somewhere" flag of each device: no camera or microphone
/// permission is needed and nothing is recorded.
enum MediaUse {
    static func cameraOrMicInUse() -> Bool { cameraInUse() || micInUse() }

    static func cameraInUse() -> Bool {
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var devices = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &devices, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &devices, 0, nil, size, &used, &ids) == noErr else { return false }
        for id in ids {
            var running = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            var value: UInt32 = 0
            var got: UInt32 = 0
            if CMIOObjectGetPropertyData(id, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &value) == noErr,
               value != 0 {
                return true
            }
        }
        return false
    }

    static func micInUse() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var devices = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &devices, 0, nil, &size) == noErr, size > 0 else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &devices, 0, nil, &size, &ids) == noErr else { return false }
        for id in ids {
            var inputs = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain)
            var streamsSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &inputs, 0, nil, &streamsSize) == noErr, streamsSize > 0 else { continue }
            var running = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var value: UInt32 = 0
            var valueSize = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(id, &running, 0, nil, &valueSize, &value) == noErr, value != 0 {
                return true
            }
        }
        return false
    }
}
