import SwiftUI

/// A hand-drawn-style orange-and-white calico cat face (Ghibli-ish soft outlines), drawn with vector paths.
struct CatView: View {
    var mood: CatMood
    var time: TimeInterval

    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / 100
            var c = ctx
            c.translateBy(x: (size.width - 100 * k) / 2, y: (size.height - 100 * k) / 2)
            c.scaleBy(x: k, y: k)
            CatArt.render(c, mood: mood, t: time)
        }
    }
}

enum CatArt {
    static let ginger = Color(red: 0.96, green: 0.62, blue: 0.28)
    static let gingerDark = Color(red: 0.80, green: 0.42, blue: 0.15)
    static let cream = Color(red: 1.0, green: 0.96, blue: 0.89)
    static let charcoal = Color(red: 0.27, green: 0.22, blue: 0.22)
    static let pink = Color(red: 0.98, green: 0.69, blue: 0.68)
    static let nose = Color(red: 0.92, green: 0.49, blue: 0.51)
    static let outline = Color(red: 0.37, green: 0.22, blue: 0.14)
    static let eye = Color(red: 0.15, green: 0.09, blue: 0.08)

    static func render(_ c0: GraphicsContext, mood: CatMood, t: Double) {
        var c = c0
        // Gentle breathing, anchored at the bottom of the face.
        let breathe = 1 + 0.014 * sin(t * 2.2)
        c.translateBy(x: 0, y: 92)
        c.scaleBy(x: 1, y: breathe)
        c.translateBy(x: 0, y: -92)

        let splay: Double = mood == .snarl ? 1 : (mood == .suspicious ? 0.35 : 0)
        let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.14
        let lw = 2.4

        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

        // Ears (behind the head). Left is ginger, right is charcoal: calico.
        func ear(left: Bool, fill: Color) {
            func m(_ x: Double) -> Double { left ? x : 100 - x }
            let tx = 22 - 10 * splay, ty = 13 + 10 * splay
            var outer = Path()
            outer.move(to: P(m(16), 54))
            outer.addQuadCurve(to: P(m(tx), ty), control: P(m(13), 26))
            outer.addQuadCurve(to: P(m(49), 33), control: P(m(36), 17))
            outer.closeSubpath()
            c.fill(outer, with: .color(fill))
            var inner = Path()
            inner.move(to: P(m(23), 44))
            inner.addQuadCurve(to: P(m(tx + 3), ty + 11), control: P(m(21), 29))
            inner.addQuadCurve(to: P(m(40), 34), control: P(m(33), 25))
            inner.closeSubpath()
            c.fill(inner, with: .color(pink))
            c.stroke(outer, with: .color(outline), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
        }
        ear(left: true, fill: ginger)
        ear(left: false, fill: charcoal)

        // Head
        let headRect = CGRect(x: 15, y: 31, width: 70, height: 58)
        let head = Path(ellipseIn: headRect)
        c.fill(head, with: .color(cream))
        c.drawLayer { l in
            l.clip(to: head)
            l.fill(Path(ellipseIn: CGRect(x: 52, y: 14, width: 52, height: 46)), with: .color(charcoal))   // right patch
            l.fill(Path(ellipseIn: CGRect(x: -2, y: 16, width: 55, height: 52)), with: .color(ginger))     // left patch
            l.fill(Path(ellipseIn: CGRect(x: 4, y: 62, width: 24, height: 22)), with: .color(ginger))      // left cheek
            // Tabby stripes on the forehead
            for (x1, y1, x2, y2) in [(31.0, 32.0, 33.0, 41.0), (39.0, 31.0, 40.0, 40.0), (23.0, 36.0, 26.0, 44.0)] {
                var s = Path()
                s.move(to: P(x1, y1))
                s.addQuadCurve(to: P(x2, y2), control: P((x1 + x2) / 2 - 2, (y1 + y2) / 2))
                l.stroke(s, with: .color(gingerDark), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            }
        }
        c.stroke(head, with: .color(outline), style: StrokeStyle(lineWidth: lw))

        // Eyes
        let lx = 36.0, rx = 64.0, ey = 58.0
        func openEye(_ cx: Double, rxs: Double, rys: Double) {
            let open = blink ? 0.12 : 1.0
            let r = CGRect(x: cx - rxs, y: ey - rys * open, width: rxs * 2, height: rys * 2 * open)
            c.fill(Path(ellipseIn: r), with: .color(eye))
            if open > 0.5 {
                c.fill(Path(ellipseIn: CGRect(x: cx - 3.1, y: ey - rys * 0.62, width: 3.6, height: 3.6)), with: .color(.white))
                c.fill(Path(ellipseIn: CGRect(x: cx + 1.2, y: ey + rys * 0.25, width: 1.8, height: 1.8)), with: .color(.white.opacity(0.85)))
            }
        }
        func arc(_ cx: Double, up: Bool) {
            var p = Path()
            p.move(to: P(cx - 5.5, ey + (up ? 2 : -1)))
            p.addQuadCurve(to: P(cx + 5.5, ey + (up ? 2 : -1)), control: P(cx, ey + (up ? -7 : 7)))
            c.stroke(p, with: .color(eye), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
        }
        func brows(strength: Double) {
            for (left, cx) in [(true, lx), (false, rx)] {
                let s: Double = left ? 1 : -1
                var p = Path()
                p.move(to: P(cx - 8 * s, ey - 11 - 2 * strength))
                p.addLine(to: P(cx + 7 * s, ey - 6 + 2 * strength))
                c.stroke(p, with: .color(outline), style: StrokeStyle(lineWidth: 2.6 + strength, lineCap: .round))
            }
        }

        switch mood {
        case .idle:
            openEye(lx, rxs: 5.2, rys: 6.6); openEye(rx, rxs: 5.2, rys: 6.6)
        case .happy:
            arc(lx, up: true); arc(rx, up: true)
            c.fill(Path(ellipseIn: CGRect(x: 21, y: 65, width: 13, height: 7)), with: .color(Color.pink.opacity(0.55)))
            c.fill(Path(ellipseIn: CGRect(x: 66, y: 65, width: 13, height: 7)), with: .color(Color.pink.opacity(0.55)))
        case .sleeping:
            arc(lx, up: false); arc(rx, up: false)
        case .suspicious:
            openEye(lx, rxs: 5.2, rys: 4.0); openEye(rx, rxs: 5.2, rys: 4.0)
            brows(strength: 0.4)
        case .snarl:
            openEye(lx, rxs: 4.8, rys: 3.0); openEye(rx, rxs: 4.8, rys: 3.0)
            brows(strength: 1)
        }

        // Nose
        var nosePath = Path()
        nosePath.move(to: P(45.5, 64))
        nosePath.addQuadCurve(to: P(54.5, 64), control: P(50, 62))
        nosePath.addQuadCurve(to: P(50, 69), control: P(54, 67.5))
        nosePath.addQuadCurve(to: P(45.5, 64), control: P(46, 67.5))
        c.fill(nosePath, with: .color(nose))
        c.stroke(nosePath, with: .color(outline.opacity(0.7)), style: StrokeStyle(lineWidth: 1, lineJoin: .round))

        // Mouth
        if mood == .snarl {
            var mouth = Path()
            mouth.move(to: P(41, 70))
            mouth.addQuadCurve(to: P(59, 70), control: P(50, 66))
            mouth.addQuadCurve(to: P(41, 70), control: P(50, 86))
            c.fill(mouth, with: .color(Color(red: 0.45, green: 0.12, blue: 0.14)))
            c.fill(Path(ellipseIn: CGRect(x: 44, y: 77, width: 12, height: 5)), with: .color(pink))
            for fx in [44.0, 53.0] {
                var fang = Path()
                fang.move(to: P(fx, 69.5)); fang.addLine(to: P(fx + 3.5, 69.5)); fang.addLine(to: P(fx + 1.75, 75.5)); fang.closeSubpath()
                c.fill(fang, with: .color(.white))
            }
            c.stroke(mouth, with: .color(outline), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        } else {
            var mouth = Path()
            mouth.move(to: P(50, 69)); mouth.addLine(to: P(50, 71))
            mouth.move(to: P(50, 71)); mouth.addQuadCurve(to: P(43.5, 72), control: P(47, 75.5))
            mouth.move(to: P(50, 71)); mouth.addQuadCurve(to: P(56.5, 72), control: P(53, 75.5))
            c.stroke(mouth, with: .color(outline), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }

        // Whiskers
        for s in [-1.0, 1.0] {
            func X(_ x: Double) -> Double { 50 + s * x }
            var w = Path()
            w.move(to: P(X(21), 67)); w.addLine(to: P(X(40), 63))
            w.move(to: P(X(21), 70)); w.addLine(to: P(X(41), 70))
            w.move(to: P(X(22), 73)); w.addLine(to: P(X(39), 76))
            c.stroke(w, with: .color(outline.opacity(0.45)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
    }
}
