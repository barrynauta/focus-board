import AppKit
import SwiftUI

/// Small always-on-top window for focus mode. It never takes keyboard focus away from your work.
@MainActor
final class FocusPanel {
    static let shared = FocusPanel()
    private var panel: NSPanel?

    func show() {
        if panel == nil {
            let width = FocusView.width
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: 150),
                            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                            backing: .buffered, defer: false)
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            p.isMovableByWindowBackground = true
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.hidesOnDeactivate = false
            let host = NSHostingView(rootView: FocusView().environmentObject(Store.shared))
            host.frame = p.contentRect(forFrameRect: p.frame)
            p.contentView = host
            if let screen = NSScreen.main?.visibleFrame {
                p.setFrameOrigin(NSPoint(x: screen.maxX - width - 20, y: screen.maxY - 170))
            }
            panel = p
        }
        panel?.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }
}

struct FocusView: View {
    @EnvironmentObject var store: Store

    private var tint: Color { store.phase == .work ? .red : .green }
    /// 340 points, plus room for the tomato when it is on.
    @MainActor static var width: CGFloat { Store.shared.config.tomato ? 430 : 340 }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if store.config.tomato {
                Tomato(mood: .of(store)).frame(width: 82, height: 82).padding(.leading, -2)
            }
            details
        }
        .padding(14)
        .frame(width: Self.width, height: 150, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tint.opacity(store.waitingForNext ? 0.9 : 0.25), lineWidth: store.waitingForNext ? 2 : 1))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 8, height: 8)
                Text(store.waitingForNext ? (store.phase == .work ? "Focus done, take a break" : "Break over") : store.phase.label)
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(String(repeating: "●", count: min(store.pomodorosToday, 12)))
                    .font(.system(size: 8)).foregroundStyle(tint.opacity(0.8))
                    .help("\(store.pomodorosToday) focus periods today")
            }
            if let b = store.blockFocus, b.key == nil || store.current?.id != b.key {
                Text(b.title).font(.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text("Planned block, until \(b.end.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if let it = store.current {
                Text(it.title).font(.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text(store.boards.count > 1 ? it.board : store.quadrant(it.quadrant).name)
                        .font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                        .background(store.quadrant(it.quadrant).swiftColor.opacity(0.18), in: Capsule())
                    Text("\(shortDuration(store.secondsToday(it.id))) today").font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Today is empty").font(.headline)
            }
            HStack {
                Text(clock(store.remaining))
                    .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(store.running ? .primary : .secondary)
                Spacer()
                button(store.waitingForNext ? "play.fill" : (store.running ? "pause.fill" : "play.fill"),
                       store.waitingForNext ? (store.phase == .work ? "Start the break" : "Start focusing") : (store.running ? "Pause" : "Resume")) {
                    store.togglePause()
                }
                button("checkmark", store.blockFocus != nil ? "Done: end this block" : "Done: tick it off on the board") { store.doneCurrent() }
                    .disabled(store.current == nil && store.blockFocus == nil)
                button("forward.fill", "Later: move to the end of Today") { store.skipCurrent() }
                    .disabled(store.todayItems.count < 2 || store.blockFocus != nil)
                button("xmark", "Stop focus mode") { store.stopFocus() }
            }
        }
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .background(.quaternary, in: Circle())
        .help(help)
    }
}
