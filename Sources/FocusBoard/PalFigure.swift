import SwiftUI

/// A path in the figure's own 160 x 240 point space (the rect is ignored on purpose).
struct Figure: Shape {
    let build: @Sendable (inout Path) -> Void
    func path(in rect: CGRect) -> Path {
        var p = Path()
        build(&p)
        return p
    }
}

private extension Path {
    mutating func m(_ x: CGFloat, _ y: CGFloat) { move(to: CGPoint(x: x, y: y)) }
    mutating func l(_ x: CGFloat, _ y: CGFloat) { addLine(to: CGPoint(x: x, y: y)) }
    mutating func q(_ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat) {
        addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
    }
    mutating func c(_ x: CGFloat, _ y: CGFloat, _ c1x: CGFloat, _ c1y: CGFloat, _ c2x: CGFloat, _ c2y: CGFloat) {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
    }

    /// A furry edge: a quadratic curve from the current point to (x, y), drawn as `count` small
    /// tufts that stick out `depth` points to the left of the direction of travel and sweep backwards.
    mutating func tufts(_ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat, count: Int, depth: CGFloat) {
        guard let a = currentPoint else { return }
        let b = CGPoint(x: x, y: y), k = CGPoint(x: cx, y: cy)
        func at(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * k.x + t * t * b.x, y: u * u * a.y + 2 * u * t * k.y + t * t * b.y)
        }
        for i in 0..<count {
            let t0 = CGFloat(i) / CGFloat(count), t1 = CGFloat(i + 1) / CGFloat(count)
            let p0 = at(t0), p1 = at(t1)
            let dx = p1.x - p0.x, dy = p1.y - p0.y
            let len = max(0.001, (dx * dx + dy * dy).squareRoot())
            let nx = dy / len, ny = -dx / len            // left of travel (y points down)
            let d = depth * (i % 2 == 0 ? 1 : 0.7)
            let tip = CGPoint(x: p0.x + dx * 0.75 + nx * d, y: p0.y + dy * 0.75 + ny * d)
            addQuadCurve(to: tip, control: CGPoint(x: p0.x + dx * 0.45 + nx * d * 0.55, y: p0.y + dy * 0.45 + ny * d * 0.55))
            addQuadCurve(to: p1, control: CGPoint(x: p0.x + dx * 0.9 + nx * d * 0.25, y: p0.y + dy * 0.9 + ny * d * 0.25))
        }
    }

    /// Short curved hair strokes at fixed pseudo-random spots inside `area`, all leaning one way.
    mutating func hairs(in area: Path, box: CGRect, count: Int, seed: UInt32, length: CGFloat, lean: CGFloat) {
        var s = seed
        func next() -> CGFloat { s = s &* 1_664_525 &+ 1_013_904_223; return CGFloat(s >> 8) / CGFloat(1 << 24) }
        var placed = 0, tries = 0
        while placed < count && tries < count * 20 {
            tries += 1
            let pt = CGPoint(x: box.minX + next() * box.width, y: box.minY + next() * box.height)
            guard area.contains(pt) else { continue }
            let len = length * (0.6 + next() * 0.6)
            m(pt.x, pt.y)
            q(pt.x + lean * len * 0.5, pt.y + len, pt.x + lean * len * 0.1, pt.y + len * 0.6)
            placed += 1
        }
    }
}

/// The Pal: an adult grizzly in a white judo gi and black belt (with a red bar), in side profile
/// facing left. Drawn as an illustration: heavier outer lines, flat shadow and light shapes, tufted
/// fur edges and light-tipped hairs on the hump. 160 x 240 points.
/// `bow` (degrees) bends the upper body forward at the hip joint, `tall` (1...1.06) lifts the chest.
struct PalFigure: View {
    var bow: Double = 0
    var tall: CGFloat = 1

    // fur
    private let fur = Color(red: 0.43, green: 0.27, blue: 0.15)
    private let furShade = Color(red: 0.27, green: 0.16, blue: 0.08)
    private let furLight = Color(red: 0.62, green: 0.44, blue: 0.27)
    private let furTips = Color(red: 0.86, green: 0.74, blue: 0.56)
    private let muzzle = Color(red: 0.66, green: 0.52, blue: 0.38)
    private let ink = Color(red: 0.13, green: 0.07, blue: 0.03)
    private let nose = Color(red: 0.09, green: 0.07, blue: 0.07)
    private let iris = Color(red: 0.78, green: 0.50, blue: 0.13)
    private let claw = Color(red: 0.90, green: 0.85, blue: 0.74)
    private let clawShade = Color(red: 0.62, green: 0.56, blue: 0.47)
    // gi
    private let gi = Color(red: 0.98, green: 0.98, blue: 0.97)
    private let giShade = Color(red: 0.80, green: 0.83, blue: 0.88)
    private let giDeep = Color(red: 0.67, green: 0.71, blue: 0.78)
    private let giInk = Color(red: 0.29, green: 0.32, blue: 0.40)
    // belt
    private let belt = Color(red: 0.12, green: 0.12, blue: 0.13)
    private let beltLight = Color(red: 0.27, green: 0.27, blue: 0.30)
    private let beltRed = Color(red: 0.78, green: 0.15, blue: 0.13)

    private let hip = UnitPoint(x: 88.0 / 160.0, y: 166.0 / 240.0)
    private let shoulder = UnitPoint(x: 102.0 / 160.0, y: 100.0 / 240.0)
    private let neck = UnitPoint(x: 90.0 / 160.0, y: 82.0 / 240.0)

    private var eyesClosed: Bool { bow > 10 }
    /// Head tilts up a little when standing tall.
    private var chinUp: Double { Double(tall - 1) * -70 }

    var body: some View {
        ZStack {
            Ellipse().fill(.black.opacity(0.16)).frame(width: 118, height: 9).position(x: 78, y: 224)
            Ellipse().fill(.black.opacity(0.12)).frame(width: 80, height: 5).position(x: 74, y: 223)
            backLeg
            frontLeg
            seat
            upperBody
                .rotationEffect(.degrees(-bow), anchor: hip)
        }
        .frame(width: 160, height: 240)
        .scaleEffect(x: 1, y: tall, anchor: .bottom)
    }

    // MARK: legs (they stay put)

    private func foot(dx: CGFloat, base: Color, shade: Color) -> some View {
        let shape = Figure { p in
            p.m(46 + dx, 223); p.l(92 + dx, 223)
            p.c(92 + dx, 207, 95 + dx, 219, 96 + dx, 211)            // heel
            p.tufts(56 + dx, 208, 74 + dx, 202, count: 5, depth: 2.6) // furry top of the foot
            p.c(38 + dx, 214, 48 + dx, 209, 40 + dx, 210)            // toes
            p.c(46 + dx, 223, 35 + dx, 219, 38 + dx, 223)
            p.closeSubpath()
        }
        let under = Figure { p in p.m(36 + dx, 216); p.c(96 + dx, 215, 60 + dx, 226, 80 + dx, 226); p.l(96 + dx, 240); p.l(30 + dx, 240); p.closeSubpath() }
        return ZStack {
            layered(shape, base, shadow: under, shadowColor: shade, line: ink, width: 2)
            // toe creases and claws, pointing forward
            Figure { p in
                for i in 0..<3 { let x = 46 + dx + CGFloat(i) * 5.5; p.m(x, 213 + CGFloat(i) * 0.6); p.q(x - 1.5, 221, x - 2.2, 216) }
            }
            .stroke(ink.opacity(0.55), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            ForEach(0..<4, id: \.self) { i in
                let x = 40.5 + dx + CGFloat(i) * 5.2, y = 214.5 + CGFloat(i) * 0.5
                clawShape(x: x, y: y, length: 7.5, angle: -12)
            }
        }
    }

    private var backLeg: some View {
        ZStack {
            foot(dx: 22, base: furShade, shade: ink.opacity(0.55))
            // trouser leg, further away: darker
            let leg = Figure { p in
                p.m(84, 168); p.l(116, 166)
                p.c(116, 206, 119, 182, 119, 196)
                p.l(86, 208)
                p.c(84, 168, 83, 196, 82, 182)
                p.closeSubpath()
            }
            layered(leg, giShade, shadow: Figure { p in p.m(100, 166); p.l(120, 166); p.l(120, 210); p.l(104, 210); p.closeSubpath() },
                    shadowColor: giDeep, line: giInk, width: 1.8)
            Figure { p in p.m(88, 204); p.q(116, 202, 102, 205) }
                .stroke(giInk.opacity(0.5), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }
    }

    private var frontLeg: some View {
        ZStack {
            foot(dx: 0, base: fur, shade: furShade)
            let leg = Figure { p in
                p.m(50, 170); p.l(90, 170)
                p.c(94, 207, 94, 184, 96, 198)
                p.q(54, 209, 74, 211)
                p.c(50, 170, 52, 194, 47, 182)
                p.closeSubpath()
            }
            layered(leg, gi, shadow: Figure { p in p.m(76, 168); p.q(82, 212, 72, 190); p.l(100, 212); p.l(100, 168); p.closeSubpath() },
                    shadowColor: giShade, line: giInk, width: 2)
            // knee fold and hem
            Figure { p in p.m(56, 186); p.q(66, 190, 60, 190); p.m(62, 196); p.q(72, 199, 66, 199) }
                .stroke(giInk.opacity(0.35), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            Figure { p in p.m(55, 205); p.q(94, 204, 74, 208) }
                .stroke(giInk.opacity(0.45), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }
    }

    /// The seat of the trousers around the hip joint: it fills the gap when the jacket tips forward.
    private var seat: some View {
        Figure { p in p.addEllipse(in: CGRect(x: 66, y: 146, width: 46, height: 40)) }
            .fill(giShade)
    }

    // MARK: upper body (bends at the hip joint)

    private var upperBody: some View {
        ZStack {
            hump
            torso
            skirt
            beltView
            head
                .rotationEffect(.degrees(chinUp), anchor: neck)
            arm
                .rotationEffect(.degrees(bow * 0.85), anchor: shoulder)
        }
    }

    /// The shoulder hump and the thick neck behind the collar, the grizzly mark.
    private var hump: some View {
        let shape = Figure { p in
            p.m(96, 96)
            p.c(108, 54, 96, 70, 99, 57)
            p.tufts(129, 72, 124, 50, count: 7, depth: 1.9)
            p.tufts(131, 104, 135, 87, count: 5, depth: 1.6)
            p.l(104, 108)
            p.closeSubpath()
        }
        let area = shape.path(in: .zero)
        return ZStack {
            layered(shape, fur, shadow: Figure { p in p.m(84, 84); p.q(128, 106, 104, 104); p.l(84, 110); p.closeSubpath() },
                    shadowColor: furShade, light: Figure { p in p.m(104, 60); p.q(130, 80, 124, 58); p.q(104, 60, 114, 74); p.closeSubpath() },
                    lightColor: furLight, line: ink, width: 2.2)
            // grizzled: light tips on the hump
            Figure { p in p.hairs(in: area, box: CGRect(x: 104, y: 52, width: 28, height: 34), count: 16, seed: 7, length: 4, lean: 0.9) }
                .stroke(furTips.opacity(0.7), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }
    }

    private var torso: some View {
        let jacket = Figure { p in
            p.m(70, 84)
            p.c(46, 126, 52, 92, 44, 108)       // chest
            p.c(50, 154, 46, 140, 47, 150)      // belly to belt
            p.l(124, 154)
            p.c(126, 100, 128, 132, 130, 112)   // back
            p.c(98, 86, 122, 90, 110, 84)       // shoulder line
            p.c(70, 84, 88, 86, 78, 84)
            p.closeSubpath()
        }
        return ZStack {
            layered(jacket, gi,
                    shadow: Figure { p in
                        p.m(108, 104); p.c(124, 154, 104, 124, 106, 150); p.l(132, 154); p.l(132, 100); p.closeSubpath()
                        p.m(46, 128); p.q(80, 154, 54, 150); p.l(46, 156); p.closeSubpath()
                    },
                    shadowColor: giShade, line: giInk, width: 2.2)
            // chest fur in the collar opening
            Figure { p in p.m(66, 86); p.l(82, 86); p.c(56, 132, 74, 104, 62, 118); p.c(66, 86, 52, 110, 56, 96); p.closeSubpath() }
                .fill(LinearGradient(colors: [fur, furShade], startPoint: .top, endPoint: .bottom))
            Figure { p in p.m(62, 92); p.l(64, 100); p.m(59, 102); p.l(61, 110); p.m(66, 96); p.l(67, 103) }
                .stroke(furLight.opacity(0.7), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            // thick collar (eri) from behind the neck down the chest, with stitching
            collar
            // folds from the armpit
            Figure { p in
                p.m(96, 116); p.c(104, 146, 102, 126, 106, 136)
                p.m(88, 126); p.q(92, 146, 86, 136)
            }
            .stroke(giInk.opacity(0.28), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }

    private var collar: some View {
        let band = Figure { p in
            p.m(104, 86); p.c(78, 84, 96, 82, 86, 82)
            p.c(56, 150, 64, 106, 54, 130)
        }
        return ZStack {
            band.stroke(giInk, style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            band.stroke(gi, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            Figure { p in p.m(104, 88); p.c(80, 87, 96, 85, 88, 85); p.c(59, 150, 67, 107, 57, 131) }
                .stroke(giShade, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            band.stroke(giInk.opacity(0.35), style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [2, 2.2]))
        }
    }

    /// The jacket below the belt.
    private var skirt: some View {
        let shape = Figure { p in
            p.m(48, 152); p.l(124, 152)
            p.c(127, 180, 127, 162, 129, 173)
            p.q(45, 180, 86, 184)
            p.c(48, 152, 45, 168, 46, 158)
            p.closeSubpath()
        }
        return ZStack {
            layered(shape, gi, shadow: Figure { p in p.m(96, 150); p.q(102, 186, 106, 168); p.l(132, 186); p.l(132, 150); p.closeSubpath() },
                    shadowColor: giShade, line: giInk, width: 2.2)
            Figure { p in p.m(58, 158); p.c(55, 179, 60, 166, 55, 172) }
                .stroke(giInk.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            Figure { p in p.m(76, 160); p.q(80, 177, 80, 168) }
                .stroke(giInk.opacity(0.25), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
    }

    private var beltView: some View {
        let band = Figure { p in p.m(46, 147); p.q(126, 145, 86, 143); p.l(126, 156); p.q(47, 159, 86, 155); p.closeSubpath() }
        let tail1 = Figure { p in p.m(44, 156); p.c(39, 183, 43, 166, 38, 176); p.l(48, 184); p.c(51, 158, 48, 175, 52, 165); p.closeSubpath() }
        let tail2 = Figure { p in p.m(50, 157); p.c(56, 182, 53, 166, 52, 176); p.l(65, 180); p.c(57, 157, 62, 170, 60, 163); p.closeSubpath() }
        return ZStack {
            layered(band, belt, light: Figure { p in p.m(46, 147); p.q(126, 145, 86, 143); p.l(126, 149); p.q(46, 150, 86, 147); p.closeSubpath() },
                    lightColor: beltLight, line: ink, width: 1.6)
            Figure { p in p.m(60, 151); p.q(122, 150, 90, 149) }
                .stroke(beltLight, style: StrokeStyle(lineWidth: 0.7, dash: [1.6, 1.6]))
            layered(tail2, belt, line: ink, width: 1.5)
            layered(tail1, belt, light: Figure { p in p.m(44, 156); p.c(39, 183, 43, 166, 38, 176); p.l(41, 183.5); p.c(46, 158, 44, 174, 46, 165); p.closeSubpath() },
                    lightColor: beltLight, line: ink, width: 1.5)
            // red bar near the end of the front tail
            Figure { p in p.m(40, 171.5); p.l(48.5, 172); p.l(48.2, 178.5); p.l(39.2, 177.8); p.closeSubpath() }
                .fill(beltRed)
            // the knot
            layered(Figure { p in p.addRoundedRect(in: CGRect(x: 40, y: 144, width: 14, height: 15), cornerSize: CGSize(width: 4, height: 4)) },
                    belt, light: Figure { p in p.addRect(CGRect(x: 40, y: 144, width: 14, height: 4)) }, lightColor: beltLight, line: ink, width: 1.5)
        }
    }

    // MARK: head

    private var headShape: Figure {
        Figure { p in
            p.m(28, 41)
            p.c(54, 31, 37, 36, 46, 33)                     // bridge of the snout, slightly dished
            p.c(68, 15, 61, 27, 60, 17)                     // the stop and the forehead
            p.c(108, 24, 80, 8, 99, 12)                     // broad round skull
            p.c(117, 56, 115, 34, 119, 45)                  // back of the head
            p.tufts(101, 90, 117, 79, count: 6, depth: 2.4) // cheek ruff
            p.c(70, 84, 92, 92, 80, 88)                     // throat
            p.c(38, 73, 58, 81, 45, 78)                     // underside of the jaw
            p.c(22, 63, 30, 70, 24, 68)                     // chin
            p.c(28, 41, 16, 57, 17, 44)
            p.closeSubpath()
        }
    }

    private var head: some View {
        ZStack {
            // far ear, then the head, then the near ear: small, round, set far back
            layered(Figure { p in p.addEllipse(in: CGRect(x: 100, y: 9, width: 14, height: 14)) }, furShade, line: ink, width: 1.8)
            headLayers
            nearEar
            face
        }
    }

    private var headLayers: some View {
        let head = headShape
        let area = head.path(in: .zero)
        return ZStack {
            head.fill(fur)
            // lighter snout, fading into the face
            head.fill(LinearGradient(stops: [.init(color: muzzle, location: 0), .init(color: muzzle, location: 0.18),
                                             .init(color: muzzle.opacity(0), location: 0.42)],
                                     startPoint: UnitPoint(x: 0.1, y: 0.25), endPoint: UnitPoint(x: 0.45, y: 0.2)))
            // light on the forehead and the top of the snout
            Figure { p in p.m(32, 41); p.c(66, 19, 46, 32, 56, 21); p.c(106, 24, 80, 9, 98, 13); p.c(70, 28, 96, 22, 80, 22); p.c(32, 41, 58, 32, 44, 37); p.closeSubpath() }
                .fill(furLight.opacity(0.75)).clipShape(head)
            // shadow under the jaw and behind the cheek
            Figure { p in p.m(26, 66); p.c(72, 72, 42, 72, 60, 74); p.c(110, 58, 92, 70, 106, 64); p.l(124, 98); p.l(16, 98); p.closeSubpath() }
                .fill(furShade.opacity(0.72)).clipShape(head)
            // fur texture on the cheek and skull
            Figure { p in p.hairs(in: area, box: CGRect(x: 68, y: 26, width: 44, height: 56), count: 30, seed: 3, length: 4, lean: 0.7) }
                .stroke(furShade.opacity(0.65), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            Figure { p in p.hairs(in: area, box: CGRect(x: 76, y: 14, width: 34, height: 22), count: 10, seed: 11, length: 3.5, lean: 0.8) }
                .stroke(furTips.opacity(0.6), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            head.stroke(ink, style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
        }
    }

    private var nearEar: some View {
        let ear = Figure { p in
            p.m(84, 20); p.c(90, 4, 81, 12, 83, 5); p.tufts(104, 14, 101, 1, count: 4, depth: 1.6); p.c(84, 20, 100, 21, 91, 22)
            p.closeSubpath()
        }
        return ZStack {
            layered(ear, fur, line: ink, width: 2)
            Figure { p in p.m(88, 17); p.c(92, 8, 87, 12, 88, 8); p.c(99, 13, 97, 7, 100, 10); p.c(88, 17, 96, 17, 92, 18); p.closeSubpath() }
                .fill(furShade)
        }
    }

    private var face: some View {
        ZStack {
            // nose: large, wet, with a nostril
            layered(Figure { p in
                p.m(13, 47); p.c(29, 39, 14, 41, 22, 38); p.c(33, 51, 34, 41, 35, 47)
                p.c(18, 56, 31, 56, 23, 57); p.c(13, 47, 14, 55, 12, 51); p.closeSubpath()
            }, nose, line: ink, width: 1.4)
            Figure { p in p.m(14, 50); p.c(21, 52.5, 15, 53.5, 18.5, 53.5) }
                .stroke(Color.black, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            Figure { p in p.m(17, 43); p.q(27, 42, 22, 40.5) }
                .stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            // mouth: closed, firm, slightly down at the corner
            Figure { p in p.m(23, 61); p.c(50, 68, 32, 66, 43, 67); p.q(56, 72, 54, 68) }
                .stroke(ink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            Figure { p in p.m(27, 64); p.q(45, 70.5, 36, 69.5) }
                .stroke(furShade.opacity(0.8), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            // whisker spots on the snout
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(furShade.opacity(0.6)).frame(width: 1.4).position(x: 31 + CGFloat(i) * 4.2, y: 55 - CGFloat(i) * 0.4)
            }
            eye
            // heavy brow ridge, low over the eye towards the snout: a calm but serious look
            Figure { p in p.m(50, 41); p.c(72, 34, 56, 34, 64, 31); p.c(52, 42, 66, 37, 58, 38); p.closeSubpath() }
                .fill(ink)
            Figure { p in p.m(66, 33); p.q(76, 40, 74, 34) }
                .stroke(furShade, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }

    private var eye: some View {
        Group {
            if eyesClosed {
                Figure { p in p.m(54, 44); p.q(66, 44, 60, 47) }
                    .stroke(ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            } else {
                ZStack {
                    let lid = Figure { p in p.m(54, 44); p.c(66, 43, 57, 40, 63, 39.5); p.c(54, 44, 64, 47.5, 58, 47); p.closeSubpath() }
                    lid.fill(iris)
                    Circle().fill(nose).frame(width: 3.6).position(x: 60.5, y: 43.4)
                    Circle().fill(.white.opacity(0.9)).frame(width: 1.3).position(x: 59.6, y: 42.4)
                    Figure { p in p.m(53.5, 44.2); p.c(66.5, 43, 57, 39.5, 63.5, 38.8) }
                        .stroke(ink, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    lid.stroke(ink.opacity(0.7), lineWidth: 0.8)
                }
            }
        }
    }

    // MARK: arm

    private var arm: some View {
        let sleeve = Figure { p in
            p.m(92, 92)
            p.c(84, 146, 82, 110, 80, 130)       // front of the arm, a slight bend at the elbow
            p.l(110, 150)                        // cuff
            p.c(120, 98, 116, 132, 122, 112)     // back of the arm
            p.c(92, 92, 114, 88, 100, 87)
            p.closeSubpath()
        }
        return ZStack {
            forearm
            layered(sleeve, gi, shadow: Figure { p in p.m(102, 96); p.c(110, 150, 108, 116, 104, 136); p.l(124, 152); p.l(124, 96); p.closeSubpath() },
                    shadowColor: giShade, line: giInk, width: 2.2)
            // elbow folds and the cuff hem
            Figure { p in
                p.m(84, 122); p.q(96, 124, 90, 126)
                p.m(86, 128); p.q(94, 132, 88, 132)
                p.m(85, 141); p.q(109, 144, 97, 145)
            }
            .stroke(giInk.opacity(0.4), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
    }

    /// Thick forearm out of the sleeve and a heavy paw hanging at the side of the thigh, long claws forward.
    private var forearm: some View {
        let shape = Figure { p in
            p.m(86, 144)
            p.tufts(84, 162, 82, 152, count: 3, depth: 2.4)
            p.c(84, 180, 80, 170, 80, 178)       // front of the paw
            p.c(108, 180, 92, 184, 102, 184)     // fingers
            p.c(108, 146, 112, 168, 110, 156)
            p.closeSubpath()
        }
        let area = shape.path(in: .zero)
        return ZStack {
            layered(shape, fur, shadow: Figure { p in p.m(98, 144); p.c(104, 184, 100, 160, 96, 176); p.l(116, 186); p.l(116, 144); p.closeSubpath() },
                    shadowColor: furShade, line: ink, width: 2.1)
            Figure { p in p.hairs(in: area, box: CGRect(x: 82, y: 146, width: 26, height: 22), count: 10, seed: 5, length: 3.5, lean: -0.3) }
                .stroke(furShade.opacity(0.7), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
            // finger creases
            Figure { p in p.m(89, 176); p.l(89, 182); p.m(95, 177); p.l(95, 183); p.m(101, 176); p.l(101, 182) }
                .stroke(ink.opacity(0.5), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            ForEach(0..<4, id: \.self) { i in
                clawShape(x: 84.5 + CGFloat(i) * 6, y: 181.5 + (i == 0 ? -0.5 : 0.6), length: 10, angle: 70)
            }
        }
    }

    // MARK: helpers

    /// A long, curved claw starting at (x, y), pointing `angle` degrees below the horizontal, curving forward (left).
    private func clawShape(x: CGFloat, y: CGFloat, length: CGFloat, angle: Double) -> some View {
        let a = angle * .pi / 180
        let dx = -cos(a) * length, dy = sin(a) * length
        // perpendicular for the width at the root
        let w: CGFloat = 1.6
        let px = sin(a) * w, py = cos(a) * w
        let tip = CGPoint(x: x + dx, y: y + dy)
        let shape = Figure { p in
            p.m(x - px, y - py)
            p.q(tip.x, tip.y, x + dx * 0.55 - px * 2.2 - dy * 0.12, y + dy * 0.55 - py * 2.2 + dx * 0.12)
            p.q(x + px, y + py, x + dx * 0.5 + px * 0.6 - dy * 0.14, y + dy * 0.5 + py * 0.6 + dx * 0.14)
            p.closeSubpath()
        }
        return ZStack {
            shape.fill(LinearGradient(colors: [clawShade, claw], startPoint: UnitPoint(x: x / 160, y: y / 240), endPoint: UnitPoint(x: tip.x / 160, y: tip.y / 240)))
            shape.stroke(ink.opacity(0.75), style: StrokeStyle(lineWidth: 0.8, lineJoin: .round))
        }
    }

    /// A flat-coloured part with an optional shadow and light shape clipped to it, then its outline.
    private func layered(_ shape: Figure, _ base: Color, shadow: Figure? = nil, shadowColor: Color = .clear,
                         light: Figure? = nil, lightColor: Color = .clear, line: Color, width: CGFloat) -> some View {
        ZStack {
            shape.fill(base)
            if let shadow { shadow.fill(shadowColor).clipShape(shape) }
            if let light { light.fill(lightColor).clipShape(shape) }
            shape.stroke(line, style: StrokeStyle(lineWidth: width, lineJoin: .round))
        }
    }
}
