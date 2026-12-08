import AppKit
import SwiftUI

/// Two minutes before a planned block starts: a small golden bell swings in at the bottom right (where
/// the bear visits), rings, and says what is coming up. Click it to send it away; it leaves by itself
/// after about seven seconds. Never takes the keyboard from the app you work in.
@MainActor
final class BellPresenter {
    static let shared = BellPresenter()
    private var panel: NSPanel?
    private var visit: Task<Void, Never>?
    private(set) var isShowing = false

    func show(text: String) {
        guard !isShowing else { return }
        isShowing = true
        let model = BellModel(text: text)
        let size = NSSize(width: 360, height: 200)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = BellHostingView(rootView: BellScene(model: model) { [weak self] in self?.dismiss(model) })
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.maxX - size.width - 12, y: f.minY + 4))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        visit = Task { [weak self] in
            await model.play()
            if !Task.isCancelled { self?.close() }
        }
    }

    private func dismiss(_ model: BellModel) {
        guard isShowing, let visit, !visit.isCancelled else { return }
        visit.cancel()
        Task { [weak self] in
            await model.leave()
            self?.close()
        }
    }

    private func close() {
        panel?.orderOut(nil)
        panel = nil
        visit = nil
        isShowing = false
    }
}

private final class BellHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class BellModel: ObservableObject {
    @Published var visible = false
    @Published var swing: Double = 0      // degrees, around the top of the bell
    @Published var bubble = false
    let text: String

    init(text: String) { self.text = text }

    func play() async {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { visible = true }
        guard await pause(0.5) else { return }
        await ring()
        withAnimation(.easeOut(duration: 0.25)) { bubble = true }
        guard await pause(2.2) else { return }
        await ring()
        guard await pause(3.0) else { return }
        await leave()
    }

    /// Three swings that die out, with a ding.
    private func ring() async {
        NSSound(named: "Glass")?.play()
        for a in [24.0, -20, 15, -10, 5, 0] {
            withAnimation(.easeInOut(duration: 0.14)) { swing = a }
            guard await pause(0.14) else { return }
        }
    }

    func leave() async {
        withAnimation(.easeInOut(duration: 0.2)) { bubble = false }
        withAnimation(.easeIn(duration: 0.4)) { visible = false }
        _ = await pause(0.45)
    }

    private func pause(_ s: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(s))
        return !Task.isCancelled
    }
}

struct BellScene: View {
    @ObservedObject var model: BellModel
    var onTap: () -> Void = {}

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
            Text(model.text)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(white: 0.12))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 210)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white)
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2))
                .opacity(model.bubble ? 1 : 0)
                .scaleEffect(model.bubble ? 1 : 0.6, anchor: .trailing)
                .padding(.trailing, 104).padding(.bottom, 58)
            BellShape(swing: model.swing)
                .frame(width: 92, height: 104)
                .padding(.trailing, 8).padding(.bottom, 8)
                .offset(x: model.visible ? 0 : 140)
                .opacity(model.visible ? 1 : 0)
        }
        .frame(width: 360, height: 200)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

/// A golden hand bell drawn with SF Symbols: it swings around its top, the clapper lags behind.
struct BellShape: View {
    var swing: Double

    var body: some View {
        let gold = LinearGradient(colors: [Color(red: 1.0, green: 0.86, blue: 0.35), Color(red: 0.85, green: 0.6, blue: 0.1)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack {
            Ellipse().fill(.black.opacity(0.18)).frame(width: 58, height: 8).blur(radius: 1.5)
                .offset(y: 48)
            ZStack {
                Circle().fill(Color(red: 0.55, green: 0.38, blue: 0.08)).frame(width: 16, height: 16)
                    .offset(x: CGFloat(-swing) * 0.35, y: 34)
                Image(systemName: "bell.fill").resizable().scaledToFit().frame(width: 76, height: 76)
                    .foregroundStyle(gold)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            }
            .rotationEffect(.degrees(swing), anchor: .top)
        }
    }
}
