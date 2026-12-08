import AppKit
import SwiftUI

/// The Pal: a grizzly in a white judo gi and black belt, drawn as a cut-out puppet from Resources/Bear
/// (posture-pal/art has the original pictures and posture-pal/art/puppet the tools that make the frames). Facing left, 160 x 240
/// points.
///
/// Resources/Bear holds legs.png (the lower legs, the same in every pose), upper-00 ... (the body above the
/// knees, from upright to the deepest bow) and puppet.json (canvas size, knee point, where the feet stand,
/// where each frame's head is, where the head goes when standing tall), all written by posture-pal/art/puppet/morph.swift.
/// Between two frames both are bent to the exact in-between head point and the next fades in over this one,
/// so the motion is continuous. Standing tall is frame 0 bent back and up. Bending is a shear and stretch
/// that keeps the knee line still. `bow` (degrees, 0...32) and `tall` (1...1.04) both animate.
struct PalFigure: View, Animatable {
    var bow: Double = 0
    var tall: CGFloat = 1

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(bow, tall) }
        set { bow = newValue.first; tall = newValue.second }
    }

    private struct Puppet: Decodable {
        struct Feet: Decodable { var x: CGFloat; var width: CGFloat; var floor: CGFloat }
        var canvas: [CGFloat]
        var knee: [CGFloat]
        var feet: Feet
        var standTall: [CGFloat]
        var heads: [[CGFloat]]
    }
    private static let puppet: Puppet = {
        guard let url = file("puppet", "json"), let d = try? Data(contentsOf: url),
              let p = try? JSONDecoder().decode(Puppet.self, from: d) else {
            return Puppet(canvas: [160, 240], knee: [80, 200], feet: .init(x: 80, width: 80, floor: 238),
                          standTall: [80, 20], heads: [[80, 20], [80, 20]])
        }
        return p
    }()
    private static let heads = puppet.heads.map { CGPoint(x: $0[0], y: $0[1]) }
    private static let standTall = CGPoint(x: puppet.standTall[0], y: puppet.standTall[1])
    private static let kneeY = puppet.knee[1]
    private static let scale = 240 / puppet.canvas[1]
    private static let size = CGSize(width: puppet.canvas[0] * scale, height: 240)

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                Ellipse().fill(.black.opacity(0.2))
                    .frame(width: Self.puppet.feet.width * Self.scale * 1.1, height: 9)
                    .blur(radius: 1.2)
                    .position(x: Self.puppet.feet.x * Self.scale, y: Self.puppet.feet.floor * Self.scale - 0.5)
                image(Self.legs)
                ForEach(layers, id: \.0) { (frame, head, opacity) in
                    image(Self.uppers[frame])
                        .transformEffect(Self.bend(Self.heads[frame], to: head))
                        .opacity(opacity)
                }
            }
            .frame(width: Self.size.width, height: Self.size.height)
            // one flat picture: the legs and the upper body are drawn and moved as a single layer,
            // so they can never slide in separately
            .drawingGroup()
        }
        // as wide as the figure needs (a deep bow reaches further than 160 points), so nothing is cut off
        .frame(width: max(160, Self.size.width), height: 240, alignment: .bottom)
    }

    /// The frames to show: index, where the head goes, opacity.
    private var layers: [(Int, CGPoint, Double)] {
        if tall > 1.0005 {
            // not clamped above 1: the spring's overshoot lifts him a little further, then settles
            let s = Double(tall - 1) / 0.04
            return [(0, lerp(Self.heads[0], Self.standTall, s), 1)]
        }
        let n = Self.heads.count
        let pos = min(max(bow, 0), 32) / 32 * Double(n - 1)
        let i = min(Int(pos), n - 2), t = pos - Double(i)
        let head = lerp(Self.heads[i], Self.heads[i + 1], t)
        // neighbouring frames are nearly the same picture: the next one simply fades in over this one
        return t < 0.001 ? [(i, head, 1)] : [(i, head, 1), (i + 1, head, t)]
    }

    private func lerp(_ p: CGPoint, _ q: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t)
    }

    /// Bend a frame at the knee line so its head moves from `head` to `target` (canvas pixels): every
    /// point moves in proportion to its height above the knees, so the knees stay where the legs are.
    private static func bend(_ head: CGPoint, to target: CGPoint) -> CGAffineTransform {
        let dx = (target.x - head.x) * scale, dy = (target.y - head.y) * scale
        let knee = kneeY * scale, l = (kneeY - head.y) * scale
        return CGAffineTransform(a: 1, b: 0, c: -dx / l, d: 1 - dy / l, tx: dx * knee / l, ty: dy * knee / l)
    }

    private func image(_ img: NSImage) -> some View {
        Image(nsImage: img).resizable().interpolation(.high).frame(width: Self.size.width, height: Self.size.height)
    }

    /// From the app bundle, or from Resources/Bear next to the sources when run from a build folder.
    private static func file(_ name: String, _ ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Bear") { return url }
        let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/Bear/\(name).\(ext)").standardizedFileURL
        return FileManager.default.fileExists(atPath: dev.path) ? dev : nil
    }
    private static func load(_ name: String) -> NSImage { file(name, "png").flatMap { NSImage(contentsOf: $0) } ?? NSImage() }
    private static let legs = load("legs")
    private static let uppers: [NSImage] = heads.indices.map { load(String(format: "upper-%02d", $0)) }
}
