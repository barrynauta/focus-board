import AppKit
import SwiftUI

// MARK: - Animation state

/// One visit of the Pal: steps in, does its moves, says its line in a bubble, leaves.
@MainActor
public final class PalModel: ObservableObject {
    @Published public var visible = false
    @Published public var bow: Double = 0          // the bear: degrees of forward tilt
    @Published public var tall: CGFloat = 1        // the bear: vertical stretch when standing tall
    @Published public var step: Double = 0         // a sheet: from the first frame (0) to the last (1)
    @Published public var bubble = false
    public let line: String
    public let character: PalCharacter
    /// The frames when the character is a sheet; nil for the bear.
    public let sheet: SheetFrames?

    /// The posture nudges (Posture Pal, and Focus Board with "posture").
    public nonisolated static let postureLines = [
        "Sit tall",
        "Shoulders back, chest open",
        "Long neck, chin in",
        "Feet flat, sit tall",
        "Breathe in, grow tall",
    ]
    /// Said when a focus period starts (Focus Board).
    public nonisolated static let startLines = [
        "Sit tall, let's go",
        "Feet flat, one task",
        "Long neck, focus",
        "Shoulders back, begin",
    ]
    /// Said when a focus period ends: a posture reset (Focus Board).
    public nonisolated static let endLines = [
        "Stand up and stretch",
        "Shoulders back, chest open",
        "Long neck, chin in",
        "Breathe in, grow tall",
        "Look far away for a bit",
    ]

    /// `character` is who really comes (not Random): a sheet that cannot be read becomes the bear.
    public init(line: String, character: PalCharacter = .bear) {
        self.line = line
        if case .sheet(let name) = character, let frames = Sheets.frames(name) {
            self.character = character; sheet = frames
        } else {
            self.character = .bear; sheet = nil
        }
    }

    /// The whole visit, about 9 seconds. Returns early when the task is cancelled.
    public func play() async {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.8)) { visible = true }
        guard await pause(0.8) else { return }
        if sheet == nil {
            withAnimation(.easeInOut(duration: 1.0)) { bow = 32 }
            guard await pause(1.6) else { return }
            withAnimation(.easeInOut(duration: 0.9)) { bow = 0 }
            guard await pause(0.9) else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.45)) { tall = 1.04; bubble = true }
            guard await pause(4.4) else { return }
        } else {
            // the frames in order, the bubble over the middle ones
            withAnimation(.linear(duration: 2.2)) { step = 0.45 }
            guard await pause(2.2) else { return }
            withAnimation(.easeOut(duration: 0.3)) { bubble = true }
            withAnimation(.linear(duration: 1.6)) { step = 0.6 }
            guard await pause(2.6) else { return }
            withAnimation(.linear(duration: 2.0)) { step = 1 }
            guard await pause(2.2) else { return }
        }
        await leave()
    }

    public func leave() async {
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

/// Shows the Pal in a small transparent panel at the bottom right of the screen,
/// above other windows, without taking focus from the app you are working in.
@MainActor
public final class PalPresenter {
    public static let shared = PalPresenter()
    /// Who comes on the next visit: a character, or Random. Each app sets it from its own setting.
    public var character: PalCharacter = .bear
    /// When set, asked at each visit instead of `character`, so a setting changed in a file counts at once.
    public var choose: (() -> PalCharacter)?
    private var last: PalCharacter?
    private var panel: NSPanel?
    private var visit: Task<Void, Never>?
    public private(set) var isShowing = false

    public init() {}

    public func show(line: String) {
        guard !isShowing else { return }
        isShowing = true
        let who = (choose?() ?? character).resolve(avoiding: last)
        last = who
        let model = PalModel(line: line, character: who)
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

public struct PalScene: View {
    @ObservedObject var model: PalModel
    var onTap: () -> Void

    public init(model: PalModel, onTap: @escaping () -> Void = {}) { self.model = model; self.onTap = onTap }

    public var body: some View {
        let fig = model.sheet.map { SheetFigure.size($0) }
        ZStack(alignment: .bottomTrailing) {
            Color.clear
            SpeechBubble(text: model.line)
                .opacity(model.bubble ? 1 : 0)
                .scaleEffect(model.bubble ? 1 : 0.6, anchor: .trailing)
                .padding(.trailing, fig.map { $0.width * 0.8 } ?? 150)
                .padding(.bottom, fig.map { $0.height * 0.85 } ?? 200)
            Group {
                if let sheet = model.sheet { SheetFigure(sheet: sheet, step: model.step) } else { PalFigure(bow: model.bow, tall: model.tall) }
            }
            .padding(.trailing, 4)
            .offset(x: model.visible ? 0 : 230)
            .opacity(model.visible ? 1 : 0)
        }
        .frame(width: 300, height: 280)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

public struct SpeechBubble: View {
    let text: String

    public init(text: String) { self.text = text }

    public var body: some View {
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
