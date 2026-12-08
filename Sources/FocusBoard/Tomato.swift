import SwiftUI

/// The Pomodoro mascot: a tomato whose face follows the timer. Drawn in code (a 100 x 100 space), so it is
/// sharp at any size. Determined with a white headband while you focus, a blank look when paused, dozing
/// during a break, cheering when a focus period is done, eyes wide when the break is over.
struct Tomato: View {
    enum Mood: String, CaseIterable {
        case focus, paused, rest, done, ready

        var help: String {
            switch self {
            case .focus: return "Focusing"
            case .paused: return "Paused"
            case .rest: return "On a break"
            case .done: return "Focus period done!"
            case .ready: return "Break over, ready?"
            }
        }
    }

    var mood: Mood
    /// false for still pictures (screenshots): the pose at t = 0, eyes open.
    var animated = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated)) { tl in
            let t = animated ? tl.date.timeIntervalSinceReferenceDate : 0
            Canvas { ctx, size in
                let s = min(size.width, size.height) / 100
                ctx.translateBy(x: (size.width - 100 * s) / 2, y: (size.height - 100 * s) / 2)
                ctx.scaleBy(x: s, y: s)
                Self.draw(&ctx, mood: mood, t: t)
            }
        }
        .help(mood.help)
        .accessibilityLabel("Tomato: \(mood.help)")
    }

    // MARK: drawing

    private static let red = [Color(red: 1, green: 0.48, blue: 0.36), Color(red: 0.93, green: 0.23, blue: 0.17),
                              Color(red: 0.76, green: 0.15, blue: 0.10)]
    private static let ink = Color(red: 0.17, green: 0.10, blue: 0.09)
    private static let leaf = Color(red: 0.25, green: 0.62, blue: 0.23)
    private static let leafDark = Color(red: 0.17, green: 0.48, blue: 0.17)

    private static var shape: Path {
        var p = Path()
        p.move(to: CGPoint(x: 50, y: 27))
        p.addCurve(to: CGPoint(x: 94, y: 54), control1: CGPoint(x: 63, y: 19), control2: CGPoint(x: 93, y: 24))
        p.addCurve(to: CGPoint(x: 50, y: 93), control1: CGPoint(x: 95, y: 79), control2: CGPoint(x: 74, y: 93))
        p.addCurve(to: CGPoint(x: 6, y: 54), control1: CGPoint(x: 26, y: 93), control2: CGPoint(x: 5, y: 79))
        p.addCurve(to: CGPoint(x: 50, y: 27), control1: CGPoint(x: 7, y: 24), control2: CGPoint(x: 37, y: 19))
        p.closeSubpath()
        return p
    }

    private static func draw(_ ctx: inout GraphicsContext, mood: Mood, t: Double) {
        // the motion, around the bottom centre: breathing, swaying, bouncing
        var dy = 0.0, scale = 1.0, angle = 0.0
        switch mood {
        case .focus: scale = 1 + 0.022 * sin(t * 2 * .pi / 3)
        case .rest: angle = 3.5 * sin(t * 2 * .pi / 4)
        case .done: dy = -5 * abs(sin(t * 2 * .pi / 1.4))
        case .ready: dy = -2.5 * abs(sin(t * 2 * .pi / 0.9))
        case .paused: break
        }
        // the shadow stays on the floor
        let lift = -dy / 5
        ctx.fill(Path(ellipseIn: CGRect(x: 22 + lift * 4, y: 91, width: 56 - lift * 8, height: 7)), with: .color(.black.opacity(0.14 - lift * 0.05)))
        ctx.translateBy(x: 50, y: 93 + dy)
        ctx.rotate(by: .degrees(angle))
        ctx.scaleBy(x: 1 / sqrt(scale), y: scale)
        ctx.translateBy(x: -50, y: -93)

        // body, lobes, shine
        ctx.fill(shape, with: .radialGradient(Gradient(colors: red), center: CGPoint(x: 36, y: 42), startRadius: 2, endRadius: 64))
        for (a, b, c, d) in [((31.0, 31.0), (18.0, 46.0), (18.0, 70.0), (30.0, 87.0)), ((69, 31), (82, 46), (82, 70), (70, 87))] {
            var lobe = Path()
            lobe.move(to: CGPoint(x: a.0, y: a.1))
            lobe.addCurve(to: CGPoint(x: d.0, y: d.1), control1: CGPoint(x: b.0, y: b.1), control2: CGPoint(x: c.0, y: c.1))
            ctx.stroke(lobe, with: .color(red[2].opacity(0.35)), lineWidth: 1.4)
        }
        var shine = ctx
        shine.translateBy(x: 27, y: 41)
        shine.rotate(by: .degrees(-28))
        shine.fill(Path(ellipseIn: CGRect(x: -8, y: -4.5, width: 16, height: 9)), with: .color(.white.opacity(0.42)))

        // the headband while focusing: white, along the curve of the body, tails on the right
        if mood == .focus {
            var band = Path()
            band.move(to: CGPoint(x: 4, y: 45))
            band.addCurve(to: CGPoint(x: 96, y: 45), control1: CGPoint(x: 28, y: 30), control2: CGPoint(x: 72, y: 30))
            band.addLine(to: CGPoint(x: 96, y: 53))
            band.addCurve(to: CGPoint(x: 4, y: 53), control1: CGPoint(x: 72, y: 38), control2: CGPoint(x: 28, y: 38))
            band.closeSubpath()
            var clipped = ctx
            clipped.clip(to: shape)
            clipped.fill(band, with: .color(Color(white: 0.97)))
            clipped.stroke(band, with: .color(.black.opacity(0.18)), lineWidth: 0.8)
            let flutter = 2.5 * sin(t * 2 * .pi / 0.8)
            for (dx, len) in [(0.0, 14.0), (2.5, 11.0)] {
                var tail = Path()
                tail.move(to: CGPoint(x: 87, y: 46 + dx))
                tail.addCurve(to: CGPoint(x: 99, y: 55 + dx * 3 + flutter), control1: CGPoint(x: 93, y: 45 + dx), control2: CGPoint(x: 97, y: 49 + dx))
                tail.addLine(to: CGPoint(x: 99 - len * 0.25, y: 58 + dx * 3 + flutter))
                tail.addCurve(to: CGPoint(x: 87, y: 51 + dx), control1: CGPoint(x: 93, y: 52 + dx), control2: CGPoint(x: 90, y: 50 + dx))
                tail.closeSubpath()
                ctx.fill(tail, with: .color(Color(white: 0.95)))
                ctx.stroke(tail, with: .color(.black.opacity(0.18)), lineWidth: 0.7)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: 84, y: 45, width: 6, height: 7)), with: .color(Color(white: 0.93)))
        }

        // calyx and stem
        for deg in [158.0, 205.0, 250.0, 290.0, 335.0, 22.0] {
            var l = ctx
            l.translateBy(x: 50, y: 25)
            l.rotate(by: .degrees(deg))
            let len = deg == 250 || deg == 290 ? 12.0 : 17.0
            var p = Path()
            p.move(to: .zero)
            p.addCurve(to: CGPoint(x: len, y: 0), control1: CGPoint(x: len * 0.3, y: -5), control2: CGPoint(x: len * 0.75, y: -3.5))
            p.addCurve(to: .zero, control1: CGPoint(x: len * 0.75, y: 3.5), control2: CGPoint(x: len * 0.3, y: 5))
            l.fill(p, with: .color(leaf))
            l.stroke(p, with: .color(leafDark), lineWidth: 0.9)
        }
        var stem = Path()
        stem.move(to: CGPoint(x: 50, y: 25))
        stem.addCurve(to: CGPoint(x: 55, y: 12), control1: CGPoint(x: 50, y: 19), control2: CGPoint(x: 51, y: 14))
        ctx.stroke(stem, with: .color(leafDark), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))

        // cheeks
        for x in [27.0, 73.0] {
            ctx.fill(Path(ellipseIn: CGRect(x: x - 5.5, y: 67, width: 11, height: 6)), with: .color(Color(red: 1, green: 0.62, blue: 0.66).opacity(0.6)))
        }

        // eyes
        let blink = (mood == .focus || mood == .paused) && t.truncatingRemainder(dividingBy: 4.7) > 4.56
        for x in [38.0, 62.0] {
            let y = 60.0
            switch mood {
            case .rest:
                var p = Path()
                p.move(to: CGPoint(x: x - 4.5, y: y))
                p.addCurve(to: CGPoint(x: x + 4.5, y: y), control1: CGPoint(x: x - 2, y: y + 3.5), control2: CGPoint(x: x + 2, y: y + 3.5))
                ctx.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            case .done:
                var p = Path()
                p.move(to: CGPoint(x: x - 4.5, y: y + 2))
                p.addLine(to: CGPoint(x: x, y: y - 2.5))
                p.addLine(to: CGPoint(x: x + 4.5, y: y + 2))
                ctx.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
            default:
                if blink {
                    var p = Path()
                    p.move(to: CGPoint(x: x - 4, y: y + 1))
                    p.addLine(to: CGPoint(x: x + 4, y: y + 1))
                    ctx.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                } else {
                    let h = mood == .ready ? 11.0 : 9.0
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 3.7, y: y - h / 2, width: 7.4, height: h)), with: .color(ink))
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 0.2, y: y - h / 2 + 1.3, width: 2.8, height: 2.8)), with: .color(.white))
                }
            }
        }
        // brows: set while focusing, raised when the break is over
        if mood == .focus || mood == .ready {
            for (x, dir) in [(38.0, 1.0), (62.0, -1.0)] {
                var p = Path()
                let lift = mood == .ready ? -3.0 : 0
                p.move(to: CGPoint(x: x - 5 * dir, y: 50 + lift - (mood == .focus ? 1 : 0)))
                p.addLine(to: CGPoint(x: x + 4.5 * dir, y: 50 + lift + (mood == .focus ? 2.2 : -0.5)))
                ctx.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
            }
        }

        // mouth
        var m = Path()
        switch mood {
        case .focus:
            m.move(to: CGPoint(x: 45, y: 72)); m.addCurve(to: CGPoint(x: 55, y: 72), control1: CGPoint(x: 48, y: 74), control2: CGPoint(x: 52, y: 74))
            ctx.stroke(m, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        case .paused:
            m.move(to: CGPoint(x: 46, y: 72.5)); m.addLine(to: CGPoint(x: 54, y: 72.5))
            ctx.stroke(m, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        case .rest:
            m.move(to: CGPoint(x: 46.5, y: 71)); m.addCurve(to: CGPoint(x: 53.5, y: 71), control1: CGPoint(x: 48, y: 74), control2: CGPoint(x: 52, y: 74))
            ctx.stroke(m, with: .color(ink), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        case .done:
            m.move(to: CGPoint(x: 41.5, y: 69)); m.addCurve(to: CGPoint(x: 58.5, y: 69), control1: CGPoint(x: 43, y: 81), control2: CGPoint(x: 57, y: 81))
            m.closeSubpath()
            ctx.fill(m, with: .color(Color(red: 0.36, green: 0.07, blue: 0.06)))
            var tongue = ctx
            tongue.clip(to: m)
            tongue.fill(Path(ellipseIn: CGRect(x: 45, y: 73.5, width: 10, height: 6)), with: .color(Color(red: 1, green: 0.5, blue: 0.5)))
        case .ready:
            ctx.fill(Path(ellipseIn: CGRect(x: 47.3, y: 69, width: 5.4, height: 6.4)), with: .color(Color(red: 0.36, green: 0.07, blue: 0.06)))
        }

        // extras: z's while dozing, sparkles when done
        if mood == .rest {
            for (i, size) in [9.0, 7.0, 5.5].enumerated() {
                let phase = (t / 1.2 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let a = t == 0 ? 0.8 - Double(i) * 0.2 : sin(phase * .pi)
                ctx.draw(Text("z").font(.system(size: size, weight: .heavy, design: .rounded)).foregroundColor(Color(white: 0.45).opacity(a)),
                         at: CGPoint(x: 78 + Double(i) * 7, y: 30 - Double(i) * 9 - phase * 4))
            }
        }
        if mood == .done {
            for (x, y, r) in [(12.0, 30.0, 5.0), (90.0, 26.0, 4.0), (86.0, 76.0, 3.2)] {
                let k = 0.6 + 0.4 * abs(sin(t * 3 + x))
                var p = Path()
                p.move(to: CGPoint(x: x, y: y - r * k)); p.addLine(to: CGPoint(x: x + r * 0.28, y: y - r * 0.28))
                p.addLine(to: CGPoint(x: x + r * k, y: y)); p.addLine(to: CGPoint(x: x + r * 0.28, y: y + r * 0.28))
                p.addLine(to: CGPoint(x: x, y: y + r * k)); p.addLine(to: CGPoint(x: x - r * 0.28, y: y + r * 0.28))
                p.addLine(to: CGPoint(x: x - r * k, y: y)); p.addLine(to: CGPoint(x: x - r * 0.28, y: y - r * 0.28))
                p.closeSubpath()
                ctx.fill(p, with: .color(Color(red: 1, green: 0.78, blue: 0.2)))
            }
        }
    }
}

extension Tomato.Mood {
    /// The tomato's face for the state of the timer.
    @MainActor static func of(_ store: Store) -> Tomato.Mood {
        if store.waitingForNext { return store.phase == .work ? .done : .ready }
        if store.phase != .work { return .rest }
        return store.running ? .focus : .paused
    }
}
