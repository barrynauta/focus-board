import AppKit
import SwiftUI

// MARK: - Animation state

@MainActor
final class PalModel: ObservableObject {
    @Published var visible = false
    @Published var bow: Double = 0          // degrees of forward tilt
    @Published var tall: CGFloat = 1        // vertical stretch when standing tall
    @Published var bubble = false
    let line: String

    /// Said when a focus period starts.
    nonisolated static let startLines = [
        "Sit tall, let's go",
        "Feet flat, one task",
        "Long neck, focus",
        "Shoulders back, begin",
    ]
    /// Said when a focus period ends: a posture reset.
    nonisolated static let endLines = [
        "Stand up and stretch",
        "Shoulders back, chest open",
        "Long neck, chin in",
        "Breathe in, grow tall",
        "Look far away for a bit",
    ]

    /// Said by the posture nudges between focus periods (the lines of Posture Pal).
    nonisolated static let postureLines = [
        "Sit tall",
        "Shoulders back, chest open",
        "Long neck, chin in",
        "Feet flat, sit tall",
        "Breathe in, grow tall",
    ]

    init(line: String) { self.line = line }

    /// The whole visit, about 9 seconds. Returns early when the task is cancelled.
    func play() async {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) { visible = true }
        guard await pause(0.8) else { return }
        withAnimation(.easeInOut(duration: 1.0)) { bow = 32 }
        guard await pause(1.6) else { return }
        withAnimation(.easeInOut(duration: 0.9)) { bow = 0 }
        guard await pause(0.9) else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.45)) { tall = 1.04; bubble = true }
        guard await pause(4.4) else { return }
        await leave()
    }

    func leave() async {
        withAnimation(.easeInOut(duration: 0.3)) { tall = 1; bubble = false }
        withAnimation(.easeIn(duration: 0.45)) { visible = false }
        _ = await pause(0.5)
    }

    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }
}

// MARK: - Window

private final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// From Posture Pal (same author, MIT). Shows the Pal in a small transparent panel at the bottom right of the screen,
/// above other windows, without taking focus from the app you are working in.
@MainActor
final class PalPresenter {
    private var panel: NSPanel?
    private var visit: Task<Void, Never>?
    private(set) var isShowing = false

    static let shared = PalPresenter()

    func show(line: String) {
        guard !isShowing else { return }
        isShowing = true
        let model = PalModel(line: line)
        let size = NSSize(width: 300, height: 280)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = ClickThroughHostingView(rootView: PalScene(model: model) { [weak self] in
            self?.dismissEarly(model)
        })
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

    private func dismissEarly(_ model: PalModel) {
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

// MARK: - Scene: the Pal plus the speech bubble

struct PalScene: View {
    @ObservedObject var model: PalModel
    var onTap: () -> Void = {}

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
            SpeechBubble(text: model.line)
                .opacity(model.bubble ? 1 : 0)
                .scaleEffect(model.bubble ? 1 : 0.6, anchor: .trailing)
                .padding(.trailing, 150)
                .padding(.bottom, 200)
            PalFigure(bow: model.bow, tall: model.tall)
                .padding(.trailing, 4)
                .offset(x: model.visible ? 0 : 200)
                .opacity(model.visible ? 1 : 0)
        }
        .frame(width: 300, height: 280)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

struct SpeechBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(Color(white: 0.12))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 130)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.white)
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2))
            .overlay(alignment: .bottomTrailing) {
                Triangle().fill(.white).frame(width: 14, height: 12).offset(x: -10, y: 10)
            }
    }
}

private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

