import AppKit
import SwiftUI

/// The Pal: a grizzly in a white judo gi and black belt, drawn as a cut-out puppet from Resources/Bear
/// (posture-pal/art has the original pictures). Facing left, 160 x 240 points.
///
/// legs.png is the lower legs, the same in every pose. upper-00 ... upper-39 are the body above the knees,
/// from upright to the deepest bow, rendered by posture-pal/art/puppet/morph.swift from five drawings: the head travels
/// at an even pace along one smooth curve through the drawings' head positions, each drawing is bent at
/// the knees (a shear and stretch that keeps the knee line still) to put its head on the curve, and between
/// two drawings the frames are optical-flow morphs, so folds and paws move instead of dissolving.
/// Here frame i has its head at point i/39 of the same curve; between two frames both are bent to the
/// exact head point and blended, so the motion is continuous. Standing tall is frame 0 bent back and up.
/// `bow` (degrees, 0...32) and `tall` (1...1.04) both animate.
struct PalFigure: View, Animatable {
    var bow: Double = 0
    var tall: CGFloat = 1

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(bow, tall) }
        set { bow = newValue.first; tall = newValue.second }
    }

    // Measured on the drawings, in pixels of the 325 x 498 canvas.
    private static let canvas = CGSize(width: 325, height: 498)
    private static let kneeY: CGFloat = 405
    /// Where the head is in the five drawings (centroid of its top 70 rows): the nodes of the head's path.
    private static let heads: [CGPoint] = [
        CGPoint(x: 122.5, y: 82.4), CGPoint(x: 117.7, y: 87.1), CGPoint(x: 115.0, y: 97.2),
        CGPoint(x: 118.0, y: 114.0), CGPoint(x: 122.8, y: 124.2),
    ]
    private static let upright = CGPoint(x: 147.6, y: 78.2)   // drawing 1 swung back at the knees, same length
    private static let standTall = CGPoint(x: 161, y: 73.4)   // further back, 1% longer
    /// Where the feet stand: centre, width and floor line, for the shadow.
    private static let feet = (x: CGFloat(171.5), width: CGFloat(155), floor: CGFloat(481))

    /// The head's path: a Catmull-Rom curve through upright and the five drawn heads, sampled densely,
    /// with each sample's share of the curve's length, so equal steps of bow are equal steps of the head.
    private static let nodes = [upright] + heads
    private static let path: [(CGPoint, Double)] = {
        var pts: [CGPoint] = []
        for i in 0..<(nodes.count - 1) {
            let p0 = nodes[max(i - 1, 0)], p1 = nodes[i], p2 = nodes[i + 1], p3 = nodes[min(i + 2, nodes.count - 1)]
            for j in 0..<40 {
                let t = Double(j) / 40, t2 = t * t, t3 = t2 * t
                func c(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                    0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (3 * b - a - 3 * c + d) * t3)
                }
                pts.append(CGPoint(x: c(p0.x, p1.x, p2.x, p3.x), y: c(p0.y, p1.y, p2.y, p3.y)))
            }
        }
        pts.append(nodes.last!)
        var len = [0.0]
        for i in 1..<pts.count { len.append(len[i - 1] + hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)) }
        return pts.indices.map { (pts[$0], len[$0] / len.last!) }
    }()

    private static func head(at f: Double) -> CGPoint {
        guard let i = path.firstIndex(where: { $0.1 >= f }), i > 0 else { return path[0].0 }
        let (p, a) = path[i - 1], (q, b) = path[i]
        let t = b > a ? (f - a) / (b - a) : 0
        return CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t)
    }

    private static let scale = 240 / canvas.height
    private static let size = CGSize(width: canvas.width * scale, height: 240)

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                Ellipse().fill(.black.opacity(0.2))
                    .frame(width: Self.feet.width * Self.scale * 1.1, height: 9)
                    .blur(radius: 1.2)
                    .position(x: Self.feet.x * Self.scale, y: Self.feet.floor * Self.scale - 0.5)
                image(Self.legs)
                ForEach(layers, id: \.0) { (frame, head, opacity) in
                    image(Self.uppers[frame])
                        .transformEffect(Self.bend(Self.frameHead(frame), to: head))
                        .opacity(opacity)
                }
            }
            .frame(width: Self.size.width, height: Self.size.height)
        }
        .frame(width: 160, height: 240, alignment: .bottom)
    }

    /// The frames to show: index, where the head goes, opacity.
    private var layers: [(Int, CGPoint, Double)] {
        if tall > 1.0005 {
            // not clamped above 1: the spring's overshoot lifts him a little further, then settles
            let s = Double(tall - 1) / 0.04
            return [(0, lerp(Self.upright, Self.standTall, s), 1)]
        }
        let f = min(max(bow, 0), 32) / 32
        let pos = f * Double(Self.frames - 1)
        let i = min(Int(pos), Self.frames - 2), t = pos - Double(i)
        let head = Self.head(at: f)
        // neighbouring frames are nearly the same picture: the next one simply fades in over this one
        return t < 0.001 ? [(i, head, 1)] : [(i, head, 1), (i + 1, head, t)]
    }

    private static let frames = 40
    private static func frameHead(_ i: Int) -> CGPoint { head(at: Double(i) / Double(frames - 1)) }

    private func lerp(_ p: CGPoint, _ q: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t)
    }

    /// Bend a drawing at the knee line so its head moves from `head` to `target` (canvas pixels): every
    /// point moves in proportion to its height above the knees, so the knees stay where the legs are.
    private static func bend(_ head: CGPoint, to target: CGPoint) -> CGAffineTransform {
        let dx = (target.x - head.x) * scale, dy = (target.y - head.y) * scale
        let knee = kneeY * scale, l = (kneeY - head.y) * scale
        return CGAffineTransform(a: 1, b: 0, c: -dx / l, d: 1 - dy / l, tx: dx * knee / l, ty: dy * knee / l)
    }

    private func image(_ img: NSImage) -> some View {
        Image(nsImage: img).resizable().interpolation(.high).frame(width: Self.size.width, height: Self.size.height)
    }

    /// Loaded once: from the app bundle, or from Resources/Bear next to the sources when run from a build folder.
    private static func load(_ name: String) -> NSImage {
        if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Bear"),
           let img = NSImage(contentsOf: url) { return img }
        let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/Bear/\(name).png").standardizedFileURL
        return NSImage(contentsOf: dev) ?? NSImage()
    }
    private static let legs = load("legs")
    private static let uppers: [NSImage] = (0..<frames).map { load(String(format: "upper-%02d", $0)) }
}
