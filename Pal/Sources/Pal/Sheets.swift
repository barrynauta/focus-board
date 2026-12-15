import AppKit
import ImageIO
import SwiftUI
import Vision

/// Characters from a sheet: one PNG with 4 x 4 drawings of the same figure on a white background, read in
/// order (left to right, top to bottom) as one visit. Built in: Resources/Sheets. Your own: any PNG in
/// ~/Library/Application Support/Pal/Characters, picked up while the app runs, no rebuild needed.
///
/// A sheet is cut once: the first visit cuts it (well under a second) and keeps the 16 frames in
/// ~/Library/Caches/Pal, under the sheet's name and date. Later visits, also after a restart, read those.
/// A changed sheet has a new date, so it is cut again.
///
/// Close poses (the bamboo panda) also get three in-between frames per pair, morphed with optical flow, so
/// details move instead of fading. That runs in the background after the first cut (about 10 seconds the
/// first time, mostly warming up Apple's Vision) and is cached in a `smooth` folder next to the frames; until
/// it is ready the plain frames play.
@MainActor
public enum Sheets {
    public static var userFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pal/Characters", isDirectory: true)
    }

    /// Makes the folder for your own sheets and opens it in the Finder.
    public static func openUserFolder() {
        try? FileManager.default.createDirectory(at: userFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(userFolder)
    }

    /// The names of all sheets: built in first, then your own (a name of your own hides a built-in one).
    public static func names() -> [String] {
        let builtIn = pngs(in: PalFiles.folder("Sheets"))
        let own = pngs(in: userFolder)
        return builtIn.filter { !own.contains($0) } + own
    }

    /// A sheet's file: a path, or a name in your folder or the built-in one.
    public static func url(_ name: String) -> URL? {
        let fm = FileManager.default
        if name.contains("/") {
            let path = (name as NSString).expandingTildeInPath
            return fm.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        for folder in [userFolder, PalFiles.folder("Sheets")].compactMap({ $0 }) {
            let url = folder.appendingPathComponent(name + ".png")
            if fm.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    private static var loaded: [String: SheetFrames] = [:]
    private static var smoothing: Set<String> = []

    /// The frames of a sheet: from memory, from the cache folder (smooth ones first), or cut now.
    public static func frames(_ name: String) -> SheetFrames? {
        guard let url = url(name),
              let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        else { return nil }
        let key = url.path + "@" + String(Int(date.timeIntervalSince1970))
        if let f = loaded[key] { return f }
        let stamp = ((url.lastPathComponent as NSString).deletingPathExtension) + "-" + String(Int(date.timeIntervalSince1970))
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pal/\(stamp)", isDirectory: true)
        let smooth = cache.appendingPathComponent("smooth", isDirectory: true)
        removeOldCuts(of: stamp, in: cache.deletingLastPathComponent())
        if let f = SheetFrames.read(smooth, smooth: true) { loaded[key] = f; return f }
        guard let f = SheetFrames.read(cache) ?? SheetCutter.cut(url).map({ $0.write(cache); return $0 }) else { return nil }
        loaded[key] = f
        if !f.posed && !smoothing.contains(key) {
            smoothing.insert(key)
            let plain = f.frames
            Task.detached(priority: .utility) {
                guard let s = Morpher.inbetween(plain, steps: 4) else { return }
                s.write(smooth)
                await MainActor.run { Sheets.loaded[key] = s }
            }
        }
        return f
    }

    /// Older cuts of the same sheet ("panda-bamboo-<other date>") are not needed any more.
    private static func removeOldCuts(of stamp: String, in folder: URL) {
        let base = String(stamp[..<stamp.lastIndex(of: "-")!])
        let items = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for item in items where item != stamp && item.hasPrefix(base + "-") && Int(item.dropFirst(base.count + 1)) != nil {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(item))
        }
    }

    /// Cuts every sheet that is not cut yet and starts the in-betweens, so the first visit of each is ready.
    public static func prepare() { for name in names() { _ = frames(name) } }

    private static func pngs(in folder: URL?) -> [String] {
        guard let folder, let items = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return items.filter { $0.lowercased().hasSuffix(".png") }.map { ($0 as NSString).deletingPathExtension }.sorted()
    }
}

/// The frames of one sheet, all on one canvas: the feet of each row on the same floor line (so a jump stays
/// a jump), the body in the middle.
public final class SheetFrames: @unchecked Sendable {
    public let frames: [CGImage]
    public var aspect: CGFloat { frames.first.map { CGFloat($0.width) / CGFloat($0.height) } ?? 1 }
    /// True when neighbouring frames are far apart (a martial-arts form, not a panda eating): a fade between
    /// such poses looks like two pictures on top of each other, so these play pose to pose with a small hop.
    public let posed: Bool
    /// True for frames with morphed in-betweens: they cross-fade all the way, with no hold.
    public let smooth: Bool

    init(_ frames: [CGImage], smooth: Bool = false) {
        self.frames = frames; self.smooth = smooth
        posed = smooth ? false : Self.overlap(frames) < 0.8
    }

    /// How much the shapes of neighbouring frames cover each other, on average: 1 is the same shape.
    /// The bamboo panda is about 0.94, the martial-arts panda about 0.64.
    static func overlap(_ frames: [CGImage]) -> Double {
        let n = 48
        let masks: [[Bool]] = frames.map { img in
            var px = [UInt8](repeating: 0, count: n * n * 4)
            px.withUnsafeMutableBytes { buf in
                let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.interpolationQuality = .medium
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n))
            }
            return (0..<n * n).map { px[$0 * 4 + 3] > 80 }
        }
        guard masks.count > 1 else { return 1 }
        var sum = 0.0
        for (a, b) in zip(masks, masks.dropFirst()) {
            var both = 0, either = 0
            for i in a.indices { if a[i] && b[i] { both += 1 }; if a[i] || b[i] { either += 1 } }
            sum += either == 0 ? 1 : Double(both) / Double(either)
        }
        return sum / Double(masks.count - 1)
    }

    static func read(_ folder: URL, smooth: Bool = false) -> SheetFrames? {
        var out: [CGImage] = []
        for i in 0..<64 {
            let url = folder.appendingPathComponent(String(format: "frame-%02d.png", i))
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { break }
            out.append(img)
        }
        return out.isEmpty ? nil : SheetFrames(out, smooth: smooth)
    }

    func write(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (i, img) in frames.enumerated() {
            let rep = NSBitmapImageRep(cgImage: img)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: folder.appendingPathComponent(String(format: "frame-%02d.png", i)))
        }
    }
}

/// Cuts a sheet into frames: the white around each drawing becomes see-through (filled in from the edges of
/// its cell, so the white of a face or a gi inside the outline stays), then the frames are lined up.
enum SheetCutter {
    static let grid = 4

    static func cut(_ url: URL) -> SheetFrames? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let W = image.width, H = image.height
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var sheet = [UInt8](repeating: 0, count: W * H * 4)
        sheet.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: W, height: H))
        }
        let cw = W / grid, ch = H / grid
        let seal = max(2, Int((6 * Double(cw) / 512).rounded()))   // gaps in a sketchy outline up to 2 x this
        struct Cell { var px: [UInt8]; var x0 = 0, y0 = 0, x1 = 0, y1 = 0; var mid = 0.0 }
        var cells: [Cell] = []
        for r in 0..<grid {
            for c in 0..<grid {
                var px = [UInt8](repeating: 0, count: cw * ch * 4)
                for y in 0..<ch {
                    let from = ((r * ch + y) * W + c * cw) * 4
                    px.replaceSubrange(y * cw * 4 ..< (y + 1) * cw * 4, with: sheet[from ..< from + cw * 4])
                }
                clear(&px, cw, ch, seal)
                var cell = Cell(px: px)
                var xs0 = cw, ys0 = ch, xs1 = -1, ys1 = -1
                for y in 0..<ch { for x in 0..<cw where px[(y * cw + x) * 4 + 3] > 40 {
                    xs0 = min(xs0, x); xs1 = max(xs1, x); ys0 = min(ys0, y); ys1 = max(ys1, y)
                } }
                guard xs1 >= 0 else { continue }   // an empty cell
                // the middle of the body: the lowest third (body and feet), not the arms
                let low = ys0 + (ys1 - ys0) * 2 / 3
                var lx0 = cw, lx1 = 0
                for y in low...ys1 { for x in 0..<cw where px[(y * cw + x) * 4 + 3] > 40 { lx0 = min(lx0, x); lx1 = max(lx1, x) } }
                cell.x0 = xs0; cell.y0 = ys0; cell.x1 = xs1; cell.y1 = ys1; cell.mid = Double(lx0 + lx1) / 2
                cells.append(cell)
            }
        }
        guard !cells.isEmpty else { return nil }
        // each row stands on its lowest feet; frames higher up in their row (a jump) stay higher
        let perRow = max(1, (cells.count + grid - 1) / grid)
        var floor = [Int](repeating: 0, count: cells.count)
        for i in cells.indices {
            let row = i / perRow
            floor[i] = cells.indices.filter { $0 / perRow == row }.map { cells[$0].y1 }.max()!
        }
        let left = Int(cells.map { $0.mid - Double($0.x0) }.max()!) + 6
        let right = Int(cells.map { Double($0.x1) - $0.mid }.max()!) + 6
        let up = cells.indices.map { floor[$0] - cells[$0].y0 }.max()! + 6
        let CW = left + right, CH = up + 4
        var out: [CGImage] = []
        for (i, cell) in cells.enumerated() {
            var canvas = [UInt8](repeating: 0, count: CW * CH * 4)
            let dx = left - Int(cell.mid.rounded()), dy = (CH - 2) - floor[i]
            for y in cell.y0...cell.y1 {
                let ty = y + dy
                guard ty >= 0, ty < CH else { continue }
                for x in cell.x0...cell.x1 {
                    let tx = x + dx, s = (y * cw + x) * 4
                    guard tx >= 0, tx < CW, cell.px[s + 3] > 0 else { continue }
                    let t = (ty * CW + tx) * 4
                    canvas[t] = cell.px[s]; canvas[t + 1] = cell.px[s + 1]; canvas[t + 2] = cell.px[s + 2]; canvas[t + 3] = cell.px[s + 3]
                }
            }
            guard let provider = CGDataProvider(data: Data(canvas) as CFData),
                  let img = CGImage(width: CW, height: CH, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: CW * 4,
                                    space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            else { continue }
            out.append(img)
        }
        return out.isEmpty ? nil : SheetFrames(out)
    }

    /// Clears the background of one cell (RGBA, premultiplied) in place.
    private static func clear(_ px: inout [UInt8], _ w: Int, _ h: Int, _ seal: Int) {
        let n = w * h
        var light = [Bool](repeating: false, count: n)
        for i in 0..<n {
            let p = i * 4
            light[i] = px[p + 3] < 20 || (px[p] > 228 && px[p + 1] > 228 && px[p + 2] > 228)
        }
        // thicken the drawing first so the fill cannot slip through gaps in the outline, then let the
        // background grow back over the light pixels it lost along the outline
        let sealed = grow(light.map { !$0 }, w, h, seal)
        let reach = flood(sealed.map { !$0 }, w, h)
        var outside = grow(reach, w, h, seal + 1)
        for i in 0..<n { outside[i] = outside[i] && light[i] }
        let near = grow(outside, w, h, 1)
        for i in 0..<n {
            let p = i * 4
            if outside[i] { px[p] = 0; px[p + 1] = 0; px[p + 2] = 0; px[p + 3] = 0; continue }
            guard near[i] else { continue }
            // a light pixel on the rim gets partly see-through, so the edge is soft
            let bright = Int(min(px[p], px[p + 1], px[p + 2]))
            guard bright > 170 else { continue }
            let a = max(0, min(255, (255 - bright) * 255 / 85))
            px[p] = UInt8(Int(px[p]) * a / 255); px[p + 1] = UInt8(Int(px[p + 1]) * a / 255)
            px[p + 2] = UInt8(Int(px[p + 2]) * a / 255); px[p + 3] = UInt8(a)
        }
    }

    /// The free pixels that the edges of the cell reach.
    private static func flood(_ free: [Bool], _ w: Int, _ h: Int) -> [Bool] {
        var seen = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        func push(_ i: Int) { if free[i] && !seen[i] { seen[i] = true; stack.append(i) } }
        for x in 0..<w { push(x); push((h - 1) * w + x) }
        for y in 0..<h { push(y * w); push(y * w + w - 1) }
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            if x > 0 { push(i - 1) }
            if x < w - 1 { push(i + 1) }
            if y > 0 { push(i - w) }
            if y < h - 1 { push(i + w) }
        }
        return seen
    }

    /// Every pixel within r (a square) of a true pixel becomes true: rows, then columns.
    private static func grow(_ m: [Bool], _ w: Int, _ h: Int, _ r: Int) -> [Bool] {
        func line(_ get: (Int) -> Bool, _ n: Int, _ set: (Int) -> Void) {
            var last = -1_000_000
            var mark = [Bool](repeating: false, count: n)
            for i in 0..<n { if get(i) { last = i }; if i - last <= r { mark[i] = true } }
            last = 1_000_000
            for i in stride(from: n - 1, through: 0, by: -1) { if get(i) { last = i }; if mark[i] || last - i <= r { set(i) } }
        }
        var rows = [Bool](repeating: false, count: w * h)
        for y in 0..<h { line({ m[y * w + $0] }, w) { rows[y * w + $0] = true } }
        var out = [Bool](repeating: false, count: w * h)
        for x in 0..<w { line({ rows[$0 * w + x] }, h) { out[$0 * w + x] = true } }
        return out
    }
}

/// A sheet character on screen. `step` runs from 0 (the first frame) to 1 (the last). Close poses hold for a
/// moment, then the next one fades in quickly over it. Far-apart poses (`posed`) switch pose to pose: the
/// figure dips and squashes a little, the pose changes at the bottom of the dip, and it pops back up, a
/// tenth of a second or so, which the eye reads as a quick move.
public struct SheetFigure: View, Animatable {
    public var step: Double
    let sheet: SheetFrames

    public init(sheet: SheetFrames, step: Double = 0) { self.sheet = sheet; self.step = step }

    public var animatableData: Double {
        get { step }
        set { step = newValue }
    }

    /// 200 points high, less for a wide figure, so it fits the panel.
    public static func size(_ sheet: SheetFrames) -> CGSize {
        let h = min(200, 250 / sheet.aspect)
        return CGSize(width: h * sheet.aspect, height: h)
    }

    public var body: some View {
        let size = Self.size(sheet)
        ZStack {
            Ellipse().fill(.black.opacity(0.18))
                .frame(width: size.width * 0.5, height: 10)
                .blur(radius: 1.2)
                .offset(y: size.height / 2 - 6)
            if sheet.posed {
                let (i, squash) = pose
                Image(decorative: sheet.frames[i], scale: 1).resizable().interpolation(.high)
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(x: 1 + 0.03 * squash, y: 1 - 0.05 * squash, anchor: .bottom)
            } else {
                ForEach(layers, id: \.0) { (i, opacity) in
                    Image(decorative: sheet.frames[i], scale: 1).resizable().interpolation(.high)
                        .frame(width: size.width, height: size.height)
                        .opacity(opacity)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .drawingGroup()
    }

    /// Pose to pose: the frame to show and how far it is squashed (1 at the bottom of the dip, below 0 a
    /// little stretched while it pops up). Each frame's last 30% is the move to the next one.
    private var pose: (Int, CGFloat) {
        let n = sheet.frames.count
        guard n > 1 else { return (0, 0) }
        let pos = min(max(step, 0), 1) * Double(n - 1)
        let i = min(Int(pos), n - 2), u = pos - Double(i)
        switch u {
        case ..<0.7: return (i, 0)
        case ..<0.85: return (i, CGFloat(sin((u - 0.7) / 0.15 * .pi / 2)))           // down
        default:
            let t = (u - 0.85) / 0.15                                                   // up, a bit past, settle
            return (i + 1, CGFloat(t < 0.6 ? 1 - t / 0.6 * 1.3 : -0.3 * (1 - (t - 0.6) / 0.4)))
        }
    }

    private var layers: [(Int, Double)] {
        let n = sheet.frames.count
        guard n > 1 else { return [(0, 1)] }
        let pos = min(max(step, 0), 1) * Double(n - 1)
        let i = min(Int(pos), n - 2)
        // morphed in-betweens are close: fade all the way; plain frames hold 80%, then a short fade
        let fade = sheet.smooth ? pos - Double(i) : min(max((pos - Double(i) - 0.8) / 0.2, 0), 1)
        return fade < 0.001 ? [(i, 1)] : fade > 0.999 ? [(i + 1, 1)] : [(i, 1), (i + 1, fade)]
    }
}

/// In-between frames by optical flow (Apple Vision), as the bear's art/puppet/morph.swift does: both
/// neighbours are warped part of the way toward each other and blended, so a face or a bamboo stalk moves
/// instead of fading. Limbs that move far still partly fade.
enum Morpher {
    /// `steps` frames per pair (the first is the drawing itself), and the last drawing at the end.
    static func inbetween(_ frames: [CGImage], steps: Int) -> SheetFrames? {
        guard frames.count > 1, let w = frames.first?.width, let h = frames.first?.height,
              frames.allSatisfy({ $0.width == w && $0.height == h }) else { return nil }
        let px = frames.map { pixels($0, w, h) }
        var out: [CGImage] = []
        for k in 0..<(px.count - 1) {
            let a = px[k], b = px[k + 1]
            guard let fab = flow(a, b, w, h), let fba = flow(b, a, w, h) else { return nil }
            out.append(frames[k])
            for s in 1..<steps {
                let t = Double(s) / Double(steps)
                var o = [Float](repeating: 0, count: w * h * 4)
                for y in 0..<h { for x in 0..<w {
                    let i = y * w + x
                    sample(a, w, h, Double(x) - t * Double(fab[i * 2]), Double(y) - t * Double(fab[i * 2 + 1]), &o, i * 4, Float(1 - t))
                    sample(b, w, h, Double(x) - (1 - t) * Double(fba[i * 2]), Double(y) - (1 - t) * Double(fba[i * 2 + 1]), &o, i * 4, Float(t))
                } }
                guard let img = image(o, w, h, grey: false) else { return nil }
                out.append(img)
            }
        }
        out.append(frames[frames.count - 1])
        return SheetFrames(out, smooth: true)
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func pixels(_ img: CGImage, _ w: Int, _ h: Int) -> [Float] {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return px.map { Float($0) / 255 }
    }

    /// RGBA image; `grey` puts the figure on middle grey (what the flow is measured on).
    private static func image(_ img: [Float], _ w: Int, _ h: Int, grey: Bool) -> CGImage? {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            let al = img[i * 4 + 3]
            for k in 0..<4 {
                var v = img[i * 4 + k]
                if grey { v = k == 3 ? 1 : v + (1 - al) * 0.5 }
                px[i * 4 + k] = UInt8(max(0, min(255, (v * 255).rounded())))
            }
        }
        return px.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }

    /// Optical flow from the first picture to the second, x right, y down, one vector per pixel.
    private static func flow(_ from: [Float], _ to: [Float], _ w: Int, _ h: Int) -> [Float]? {
        guard let target = image(to, w, h, grey: true), let source = image(from, w, h, grey: true) else { return nil }
        let req = VNGenerateOpticalFlowRequest(targetedCGImage: target, options: [:])
        req.computationAccuracy = .high
        req.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float
        guard (try? VNImageRequestHandler(cgImage: source, options: [:]).perform([req])) != nil,
              let pb = req.results?.first?.pixelBuffer,
              CVPixelBufferGetWidth(pb) == w, CVPixelBufferGetHeight(pb) == h else { return nil }
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
        let rb = CVPixelBufferGetBytesPerRow(pb)
        var f = [Float](repeating: 0, count: w * h * 2)
        for y in 0..<h {
            let row = base.advanced(by: y * rb).assumingMemoryBound(to: Float.self)
            for x in 0..<(w * 2) { f[y * w * 2 + x] = row[x] }
        }
        return f
    }

    @inline(__always)
    private static func sample(_ img: [Float], _ w: Int, _ h: Int, _ x: Double, _ y: Double, _ o: inout [Float], _ at: Int, _ wgt: Float) {
        let x0 = Int(floor(x)), y0 = Int(floor(y)), fx = Float(x - Double(x0)), fy = Float(y - Double(y0))
        for (dx, dy, ww) in [(0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy), (1, 1, fx * fy)] {
            let xx = x0 + dx, yy = y0 + dy
            guard xx >= 0, xx < w, yy >= 0, yy < h, ww > 0 else { continue }
            let j = (yy * w + xx) * 4
            for k in 0..<4 { o[at + k] += img[j + k] * ww * wgt }
        }
    }
}
