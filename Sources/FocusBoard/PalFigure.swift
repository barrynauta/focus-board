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
}

/// The Pal: an original adult brown bear martial artist in side profile, facing left.
/// White gi, black belt with a red bar, long snout, shoulder hump, clawed paws. 160 x 240 points.
/// `bow` (degrees) bends the upper body forward at the hips, `tall` (1...1.06) lifts the chest.
struct PalFigure: View {
    var bow: Double = 0
    var tall: CGFloat = 1

    // palette
    private let giLight = Color(red: 0.99, green: 0.99, blue: 0.98)
    private let giDark = Color(red: 0.80, green: 0.82, blue: 0.85)
    private let giLine = Color(red: 0.34, green: 0.37, blue: 0.43)
    private let furLight = Color(red: 0.58, green: 0.38, blue: 0.21)
    private let furDark = Color(red: 0.36, green: 0.22, blue: 0.11)
    private let furLine = Color(red: 0.17, green: 0.09, blue: 0.04)
    private let muzzle = Color(red: 0.74, green: 0.56, blue: 0.37)
    private let muzzleDark = Color(red: 0.60, green: 0.43, blue: 0.27)
    private let nose = Color(red: 0.08, green: 0.06, blue: 0.05)
    private let claw = Color(red: 0.94, green: 0.89, blue: 0.79)
    private let beltLight = Color(red: 0.17, green: 0.17, blue: 0.19)
    private let beltDark = Color(red: 0.04, green: 0.04, blue: 0.05)
    private let beltRed = Color(red: 0.80, green: 0.16, blue: 0.14)

    private let hip = UnitPoint(x: 84.0 / 160.0, y: 150.0 / 240.0)
    private let shoulder = UnitPoint(x: 88.0 / 160.0, y: 92.0 / 240.0)
    private let neck = UnitPoint(x: 80.0 / 160.0, y: 80.0 / 240.0)

    private var eyesClosed: Bool { bow > 10 }
    /// Head tilts up a little when standing tall.
    private var chinUp: Double { Double(tall - 1) * -70 }

    var body: some View {
        ZStack {
            Ellipse().fill(.black.opacity(0.18)).frame(width: 96, height: 10).position(x: 80, y: 224)
            legs
            skirt
            upperBody
                .rotationEffect(.degrees(-bow), anchor: hip)
        }
        .frame(width: 160, height: 240)
        .scaleEffect(x: 1, y: tall, anchor: .bottom)
    }

    // MARK: legs and feet (they stay put)

    private var legs: some View {
        ZStack {
            // back leg, further away
            part(Figure { p in
                p.m(84, 170); p.l(112, 170); p.q(108, 212, 113, 192); p.l(88, 212); p.q(84, 170, 83, 192)
                p.closeSubpath()
            }, giDark, giDark)
            part(Figure { p in p.addRoundedRect(in: CGRect(x: 82, y: 205, width: 34, height: 16), cornerSize: CGSize(width: 8, height: 8)) },
                 furDark, furDark, line: furLine)
            // front leg
            part(Figure { p in
                p.m(56, 170); p.l(92, 170); p.q(88, 213, 93, 192); p.l(60, 213); p.q(56, 170, 53, 192)
                p.closeSubpath()
            }, giLight, giDark)
            Figure { p in p.m(74, 182); p.q(73, 208, 77, 194) }
                .stroke(giLine.opacity(0.3), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            part(Figure { p in p.addRoundedRect(in: CGRect(x: 46, y: 205, width: 44, height: 17), cornerSize: CGSize(width: 8.5, height: 8.5)) },
                 furLight, furDark, line: furLine)
        }
    }

    /// Lower jacket and belt: they stay at the hips during the bow.
    private var skirt: some View {
        ZStack {
            part(Figure { p in
                p.m(52, 148); p.l(48, 178); p.q(116, 178, 82, 184); p.l(114, 148); p.closeSubpath()
            }, giLight, giDark)
            Figure { p in p.m(86, 160); p.l(87, 178) }
                .stroke(giLine.opacity(0.35), lineWidth: 1.2)
            // black belt, knot and tails, red bar near the end of one tail
            part(Figure { p in p.m(50, 145); p.l(115, 143); p.l(115, 155); p.l(51, 157); p.closeSubpath() },
                 beltLight, beltDark, line: beltDark)
            RoundedRectangle(cornerRadius: 3).fill(beltDark).frame(width: 15, height: 14)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(beltDark.opacity(0.8), lineWidth: 1))
                .rotationEffect(.degrees(-5)).position(x: 51, y: 151)
            part(Figure { p in p.m(47, 156); p.q(42, 186, 41, 170); p.l(49, 187); p.q(53, 157, 49, 170); p.closeSubpath() },
                 beltLight, beltDark, line: beltDark)
            part(Figure { p in p.m(53, 157); p.q(56, 184, 52, 170); p.l(63, 183); p.q(58, 157, 60, 170); p.closeSubpath() },
                 beltLight, beltDark, line: beltDark)
            Figure { p in p.m(55.5, 175); p.l(62, 174); p.l(63, 181); p.l(56.5, 182); p.closeSubpath() }
                .fill(beltRed)
        }
    }

    // MARK: upper body (bends at the hips)

    private var upperBody: some View {
        ZStack {
            // shoulder hump, the grizzly mark, behind the collar
            part(Figure { p in
                p.m(84, 66); p.q(116, 88, 110, 64); p.l(108, 96); p.q(84, 66, 92, 86); p.closeSubpath()
            }, furLight, furDark, line: furLine)
            // broad jacket
            part(Figure { p in
                p.m(62, 82); p.q(53, 150, 44, 116); p.l(114, 148); p.q(108, 86, 120, 114)
                p.q(62, 82, 88, 70); p.closeSubpath()
            }, giLight, giDark)
            // dark chest fur in the collar opening
            Figure { p in p.m(60, 84); p.l(76, 84); p.l(58, 124); p.q(60, 84, 54, 104); p.closeSubpath() }
                .fill(LinearGradient(colors: [furDark, furLine], startPoint: .top, endPoint: .bottom))
            // thick lapel
            Figure { p in p.m(76, 84); p.q(56, 146, 58, 116) }
                .stroke(giDark, style: StrokeStyle(lineWidth: 9, lineCap: .round))
            Figure { p in p.m(76, 84); p.q(56, 146, 58, 116) }
                .stroke(giLight, style: StrokeStyle(lineWidth: 6.5, lineCap: .round))
            Figure { p in p.m(80, 86); p.q(61, 146, 63, 118) }
                .stroke(giLine.opacity(0.4), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            // gi folds
            Figure { p in p.m(96, 104); p.q(104, 132, 104, 116) }
                .stroke(giLine.opacity(0.22), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))

            head
                .rotationEffect(.degrees(chinUp), anchor: neck)

            arm
                .rotationEffect(.degrees(bow * 0.55), anchor: shoulder)
        }
    }

    private var head: some View {
        ZStack {
            // far ear, then the head, then the near ear: small and round
            part(Figure { p in p.addEllipse(in: CGRect(x: 70, y: 15, width: 17, height: 17)) }, furDark, furDark, line: furLine)
            // broad, furry head, slightly forward of the neck
            part(Figure { p in
                p.m(44, 50); p.q(74, 18, 48, 22); p.q(104, 42, 100, 18); p.q(100, 78, 114, 64)
                p.q(62, 88, 88, 92); p.q(44, 50, 44, 74); p.closeSubpath()
            }, furLight, furDark, line: furLine)
            part(Figure { p in p.addEllipse(in: CGRect(x: 84, y: 13, width: 20, height: 20)) }, furLight, furDark, line: furLine)
            Ellipse().fill(furLine.opacity(0.7)).frame(width: 9, height: 9).position(x: 94, y: 23)
            // fur tufts on the cheek and neck
            ForEach(0..<4, id: \.self) { i in
                let x = 80.0 + Double(i) * 5
                Figure { p in p.m(x, 76); p.q(x + 3, 86, x - 1, 82) }
                    .stroke(furLine.opacity(0.45), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            }

            // snout grows out of the face: tan towards the tip, no seam at the base
            Figure { p in
                p.m(60, 36); p.q(32, 42, 44, 36); p.q(28, 60, 22, 50); p.q(60, 70, 42, 70); p.closeSubpath()
            }
            .fill(LinearGradient(colors: [muzzle, muzzle, muzzle.opacity(0)], startPoint: .leading, endPoint: .trailing))
            Figure { p in p.m(56, 37); p.q(32, 42, 44, 36); p.q(28, 60, 22, 50); p.q(56, 69, 42, 70) }
                .stroke(furLine, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            Figure { p in p.addRoundedRect(in: CGRect(x: 21, y: 41, width: 13, height: 11), cornerSize: CGSize(width: 5.5, height: 5.5)) }
                .fill(nose)
            Ellipse().fill(.white.opacity(0.5)).frame(width: 3.5, height: 2).position(x: 25, y: 43.5)
            // mouth, calm
            Figure { p in p.m(29, 61); p.q(46, 64, 37, 65) }
                .stroke(furLine, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

            // small dark eye under a heavy brow, or closed while bowing
            if eyesClosed {
                Figure { p in p.m(57, 39); p.q(67, 39, 62, 43) }
                    .stroke(nose, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            } else {
                Ellipse().fill(nose).frame(width: 7, height: 7.5).position(x: 62, y: 39)
                Circle().fill(.white.opacity(0.85)).frame(width: 2.2).position(x: 61, y: 37.5)
            }
            Figure { p in p.m(54, 32); p.q(72, 31, 63, 27) }
                .stroke(furLine, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        }
    }

    private var arm: some View {
        ZStack {
            part(Figure { p in
                p.m(76, 90); p.q(100, 94, 92, 84); p.l(106, 148); p.l(82, 154); p.l(74, 124)
                p.q(76, 90, 69, 104); p.closeSubpath()
            }, giLight, giDark)
            Figure { p in p.m(78, 124); p.q(100, 120, 90, 126) }
                .stroke(giLine.opacity(0.3), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            // heavy paw with claws
            part(Figure { p in p.addRoundedRect(in: CGRect(x: 80, y: 146, width: 26, height: 24), cornerSize: CGSize(width: 11, height: 11)) },
                 furLight, furDark, line: furLine)
            ForEach(0..<4, id: \.self) { i in
                let x = 83.0 + Double(i) * 6
                Figure { p in p.m(x, 167); p.q(x - 2, 177, x + 1, 174) }
                    .stroke(claw, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
    }

    // MARK: helpers

    private func part(_ shape: Figure, _ light: Color, _ dark: Color, line: Color? = nil) -> some View {
        shape
            .fill(LinearGradient(colors: [light, dark], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.stroke(line ?? giLine, style: StrokeStyle(lineWidth: 2, lineJoin: .round)))
    }
}
