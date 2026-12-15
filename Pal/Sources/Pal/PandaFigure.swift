import AppKit
import SwiftUI

/// The panda: sits, eats bamboo, waves and cheers. 16 drawings from Resources/Panda (frame-00 ... frame-15,
/// cut from posture-pal/art/panda-sheet.png by posture-pal/art/panda/cut.py), all on one canvas with the
/// feet on the same line. `step` runs from 0 (the first drawing) to 1 (the last); between two drawings the
/// next one fades in over this one. Facing the viewer, 200 points high.
public struct PandaFigure: View, Animatable {
    public var step: Double = 0

    public init(step: Double = 0) { self.step = step }

    public var animatableData: Double {
        get { step }
        set { step = newValue }
    }

    private struct Info: Decodable { var canvas: [CGFloat]; var frames: Int }
    private static let info: Info = {
        guard let url = PalFiles.url("Panda", "panda", "json"), let d = try? Data(contentsOf: url),
              let i = try? JSONDecoder().decode(Info.self, from: d) else { return Info(canvas: [480, 480], frames: 1) }
        return i
    }()
    private static let frames: [NSImage] = (0..<max(info.frames, 1)).map { PalFiles.image("Panda", String(format: "frame-%02d", $0)) }
    public static let size = CGSize(width: 200 * info.canvas[0] / info.canvas[1], height: 200)

    public var body: some View {
        ZStack {
            Ellipse().fill(.black.opacity(0.18))
                .frame(width: Self.size.width * 0.62, height: 10)
                .blur(radius: 1.2)
                .offset(y: Self.size.height / 2 - 6)
            ForEach(layers, id: \.0) { (i, opacity) in
                Image(nsImage: Self.frames[i]).resizable().interpolation(.high)
                    .frame(width: Self.size.width, height: Self.size.height)
                    .opacity(opacity)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .drawingGroup()
    }

    private var layers: [(Int, Double)] {
        let n = Self.frames.count
        guard n > 1 else { return [(0, 1)] }
        let pos = min(max(step, 0), 1) * Double(n - 1)
        let i = min(Int(pos), n - 2), t = pos - Double(i)
        return t < 0.001 ? [(i, 1)] : [(i, 1), (i + 1, t)]
    }
}
