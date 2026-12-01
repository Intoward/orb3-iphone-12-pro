import SwiftUI

/// Tosuto-chan (トーストちゃん), the app's kawaii French toast mascot.
/// Drawn in a 200×200 design space so it scales cleanly from app icon to status badge.
struct ToastMascot: View {
    enum Mood: Equatable {
        case idle       // open eyes, ω mouth
        case happy      // ^ ^ eyes, open smile — tracking OK
        case sleepy     // closed eyes, zzz — nothing running
        case curious    // open eyes, o mouth — initialising
        case worried    // > < eyes, sweat drop — lost
        case excited    // star eyes — loop closed / IMU ready
    }

    var mood: Mood = .idle
    var size: CGFloat = 160
    /// Bounce and blink. Disable for static renders (app icon).
    var animated = true

    var body: some View {
        if animated {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                canvas(time: t)
            }
            .frame(width: size, height: size)
        } else {
            canvas(time: 0)
                .frame(width: size, height: size)
        }
    }

    private func canvas(time t: Double) -> some View {
        let bounce = animated ? sin(t * (mood == .excited ? 7 : 2.6)) : 0
        let squish = animated ? 1 + 0.025 * cos(t * (mood == .excited ? 14 : 5.2)) : 1
        // Blink for ~0.12 s every 3.7 s.
        let blinking = animated && (mood == .idle || mood == .curious) && t.truncatingRemainder(dividingBy: 3.7) < 0.12
        return Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 200
            context.translateBy(x: (canvasSize.width - 200 * s) / 2, y: (canvasSize.height - 200 * s) / 2)
            context.scaleBy(x: s, y: s)
            // Squash & stretch around the feet.
            context.translateBy(x: 100, y: 190)
            context.scaleBy(x: 2 - squish, y: squish)
            context.translateBy(x: -100, y: -190 + bounce * 4)
            ToastArt.draw(in: &context, mood: mood, blinking: blinking, time: t)
        }
    }
}

/// Vector artwork for the mascot (shared by the app icon renderer).
enum ToastArt {
    static let ink = Color(hex: 0x5B3A29)
    static let crust = Color(hex: 0xD98A45)
    static let crumb = Color(hex: 0xF8CD86)
    static let caramel = Color(hex: 0xE9A35B)
    static let butter = Color(hex: 0xFFE79A)
    static let syrup = Color(hex: 0xC46F2C)
    static let blush = Color(hex: 0xFF9EB5)
    static let pink = Color(hex: 0xFF6FA3)
    static let sky = Color(hex: 0xB8E1FF)

    static func draw(in context: inout GraphicsContext, mood: ToastMascot.Mood, blinking: Bool, time: Double) {
        let outline = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
        let thin = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)

        // Ground shadow.
        context.fill(Path(ellipseIn: CGRect(x: 46, y: 186, width: 108, height: 10)), with: .color(ink.opacity(0.18)))

        // Crust.
        let body = crustPath()
        context.fill(body, with: .color(crust))
        context.stroke(body, with: .color(ink), style: outline)

        // Custard-soaked crumb with caramelised patches.
        let inner = crumbPath()
        context.fill(inner, with: .color(crumb))
        for (x, y, w, h) in [(60.0, 148.0, 22.0, 11.0), (126.0, 160.0, 18.0, 9.0), (128.0, 98.0, 16.0, 8.0), (58.0, 98.0, 12.0, 7.0)] {
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)), with: .color(caramel.opacity(0.65)))
        }

        // Maple syrup with two drips, then the butter pat on top.
        let syrupShape = syrupPath()
        context.fill(syrupShape, with: .color(syrup.opacity(0.92)))
        context.stroke(syrupShape, with: .color(ink), style: thin)
        var shine = Path()
        shine.move(to: CGPoint(x: 78, y: 55))
        shine.addQuadCurve(to: CGPoint(x: 96, y: 50), control: CGPoint(x: 86, y: 50))
        context.stroke(shine, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        context.fill(Path(ellipseIn: CGRect(x: 98.5, y: 88, width: 3, height: 5)), with: .color(.white.opacity(0.7)))

        var butterContext = context
        butterContext.translateBy(x: 106, y: 40)
        butterContext.rotate(by: .degrees(-9))
        let butterRect = Path(roundedRect: CGRect(x: -22, y: -14, width: 44, height: 28), cornerRadius: 7)
        butterContext.fill(butterRect, with: .color(butter))
        butterContext.fill(Path(roundedRect: CGRect(x: -16, y: -10, width: 20, height: 5), cornerRadius: 2.5), with: .color(.white.opacity(0.8)))
        butterContext.stroke(butterRect, with: .color(ink), style: thin)

        // Powdered sugar.
        for (x, y) in [(52.0, 52.0), (150.0, 56.0), (138.0, 34.0), (64.0, 36.0), (160.0, 76.0), (44.0, 74.0)] {
            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3.5, height: 3.5)), with: .color(.white.opacity(0.9)))
        }

        // Blush.
        context.fill(Path(ellipseIn: CGRect(x: 54, y: 133, width: 22, height: 12)), with: .color(blush.opacity(0.85)))
        context.fill(Path(ellipseIn: CGRect(x: 124, y: 133, width: 22, height: 12)), with: .color(blush.opacity(0.85)))

        drawEyes(in: &context, mood: mood, blinking: blinking, thin: thin)
        drawMouth(in: &context, mood: mood, thin: thin)

        switch mood {
        case .worried:
            var drop = Path()
            drop.move(to: CGPoint(x: 160, y: 104))
            drop.addQuadCurve(to: CGPoint(x: 168, y: 124), control: CGPoint(x: 170, y: 114))
            drop.addArc(center: CGPoint(x: 162, y: 122), radius: 6, startAngle: .degrees(20), endAngle: .degrees(200), clockwise: false)
            drop.closeSubpath()
            context.fill(drop, with: .color(sky))
            context.stroke(drop, with: .color(ink), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        case .sleepy:
            let wobble = sin(time * 2) * 3
            for (i, size) in [14.0, 18.0, 22.0].enumerated() {
                let text = Text("z").font(.system(size: size, weight: .black, design: .rounded)).foregroundColor(ink.opacity(0.75))
                context.draw(text, at: CGPoint(x: 160 + Double(i) * 12, y: 34 - Double(i) * 14 + wobble))
            }
        case .excited:
            for (x, y, r) in [(24.0, 40.0, 9.0), (178.0, 30.0, 11.0), (184.0, 120.0, 7.0)] {
                let twinkle = 0.75 + 0.25 * sin(time * 9 + x)
                let star = Sparkle().path(in: CGRect(x: x - r * twinkle, y: y - r * twinkle, width: 2 * r * twinkle, height: 2 * r * twinkle))
                context.fill(star, with: .color(pink))
            }
        default:
            break
        }
    }

    private static func drawEyes(in context: inout GraphicsContext, mood: ToastMascot.Mood, blinking: Bool, thin: StrokeStyle) {
        for (cx, side) in [(78.0, -1.0), (122.0, 1.0)] {
            let c = CGPoint(x: cx, y: 120)
            switch mood {
            case .happy:
                var p = Path()
                p.move(to: CGPoint(x: c.x - 8, y: c.y + 4))
                p.addQuadCurve(to: CGPoint(x: c.x + 8, y: c.y + 4), control: CGPoint(x: c.x, y: c.y - 9))
                context.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            case .sleepy:
                var p = Path()
                p.move(to: CGPoint(x: c.x - 8, y: c.y))
                p.addQuadCurve(to: CGPoint(x: c.x + 8, y: c.y), control: CGPoint(x: c.x, y: c.y + 6))
                context.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            case .worried:
                var p = Path()
                // ">" on the left, "<" on the right: chevrons point towards the nose.
                p.move(to: CGPoint(x: c.x + 6 * side, y: c.y - 7))
                p.addLine(to: CGPoint(x: c.x - 6 * side, y: c.y))
                p.addLine(to: CGPoint(x: c.x + 6 * side, y: c.y + 7))
                context.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            case .excited:
                let star = Sparkle().path(in: CGRect(x: c.x - 11, y: c.y - 11, width: 22, height: 22))
                context.fill(star, with: .color(pink))
                context.stroke(star, with: .color(ink), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            case .idle, .curious:
                if blinking {
                    var p = Path()
                    p.move(to: CGPoint(x: c.x - 7, y: c.y))
                    p.addLine(to: CGPoint(x: c.x + 7, y: c.y))
                    context.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                } else {
                    let h = mood == .curious ? 21.0 : 18.0
                    context.fill(Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - h / 2, width: 14, height: h)), with: .color(ink))
                    context.fill(Path(ellipseIn: CGRect(x: c.x - 4.5, y: c.y - h / 2 + 2.5, width: 6, height: 6)), with: .color(.white))
                    context.fill(Path(ellipseIn: CGRect(x: c.x + 1, y: c.y + 3, width: 3, height: 3)), with: .color(.white.opacity(0.9)))
                }
            }
        }
    }

    private static func drawMouth(in context: inout GraphicsContext, mood: ToastMascot.Mood, thin: StrokeStyle) {
        let c = CGPoint(x: 100, y: 138)
        switch mood {
        case .happy, .excited:
            var p = Path()
            p.move(to: CGPoint(x: c.x - 9, y: c.y - 3))
            p.addQuadCurve(to: CGPoint(x: c.x + 9, y: c.y - 3), control: CGPoint(x: c.x, y: c.y + 13))
            p.closeSubpath()
            context.fill(p, with: .color(ink))
            context.fill(Path(ellipseIn: CGRect(x: c.x - 4.5, y: c.y + 1, width: 9, height: 4.5)), with: .color(blush))
        case .curious, .sleepy:
            context.stroke(Path(ellipseIn: CGRect(x: c.x - 3.5, y: c.y - 3, width: 7, height: 7)), with: .color(ink), style: thin)
        case .worried:
            var p = Path()
            p.move(to: CGPoint(x: c.x - 9, y: c.y + 2))
            p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + 1), control: CGPoint(x: c.x - 4.5, y: c.y - 4))
            p.addQuadCurve(to: CGPoint(x: c.x + 9, y: c.y + 1), control: CGPoint(x: c.x + 4.5, y: c.y + 6))
            context.stroke(p, with: .color(ink), style: thin)
        case .idle:
            var p = Path()
            p.move(to: CGPoint(x: c.x - 9, y: c.y - 2))
            p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - 1), control: CGPoint(x: c.x - 4.5, y: c.y + 7))
            p.addQuadCurve(to: CGPoint(x: c.x + 9, y: c.y - 2), control: CGPoint(x: c.x + 4.5, y: c.y + 7))
            context.stroke(p, with: .color(ink), style: thin)
        }
    }

    /// Bread slice: wide rounded crown over a straight-sided body.
    static func crustPath() -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 36, y: 176))
        p.addLine(to: CGPoint(x: 36, y: 100))
        p.addCurve(to: CGPoint(x: 32, y: 40), control1: CGPoint(x: 12, y: 94), control2: CGPoint(x: 10, y: 58))
        p.addCurve(to: CGPoint(x: 168, y: 40), control1: CGPoint(x: 58, y: 14), control2: CGPoint(x: 142, y: 14))
        p.addCurve(to: CGPoint(x: 164, y: 100), control1: CGPoint(x: 190, y: 58), control2: CGPoint(x: 188, y: 94))
        p.addLine(to: CGPoint(x: 164, y: 176))
        p.addQuadCurve(to: CGPoint(x: 150, y: 190), control: CGPoint(x: 164, y: 190))
        p.addLine(to: CGPoint(x: 50, y: 190))
        p.addQuadCurve(to: CGPoint(x: 36, y: 176), control: CGPoint(x: 36, y: 190))
        p.closeSubpath()
        return p
    }

    static func crumbPath() -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 48, y: 172))
        p.addLine(to: CGPoint(x: 48, y: 92))
        p.addCurve(to: CGPoint(x: 44, y: 50), control1: CGPoint(x: 30, y: 88), control2: CGPoint(x: 28, y: 62))
        p.addCurve(to: CGPoint(x: 156, y: 50), control1: CGPoint(x: 66, y: 30), control2: CGPoint(x: 134, y: 30))
        p.addCurve(to: CGPoint(x: 152, y: 92), control1: CGPoint(x: 172, y: 62), control2: CGPoint(x: 170, y: 88))
        p.addLine(to: CGPoint(x: 152, y: 172))
        p.addQuadCurve(to: CGPoint(x: 146, y: 178), control: CGPoint(x: 152, y: 178))
        p.addLine(to: CGPoint(x: 54, y: 178))
        p.addQuadCurve(to: CGPoint(x: 48, y: 172), control: CGPoint(x: 48, y: 178))
        p.closeSubpath()
        return p
    }

    static func syrupPath() -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 68, y: 54))
        p.addCurve(to: CGPoint(x: 142, y: 52), control1: CGPoint(x: 82, y: 42), control2: CGPoint(x: 128, y: 40))
        p.addCurve(to: CGPoint(x: 138, y: 72), control1: CGPoint(x: 152, y: 58), control2: CGPoint(x: 148, y: 70))
        p.addCurve(to: CGPoint(x: 126, y: 84), control1: CGPoint(x: 132, y: 74), control2: CGPoint(x: 132, y: 84))
        p.addCurve(to: CGPoint(x: 116, y: 74), control1: CGPoint(x: 120, y: 84), control2: CGPoint(x: 120, y: 74))
        p.addCurve(to: CGPoint(x: 104, y: 96), control1: CGPoint(x: 108, y: 74), control2: CGPoint(x: 110, y: 96))
        p.addCurve(to: CGPoint(x: 94, y: 78), control1: CGPoint(x: 96, y: 96), control2: CGPoint(x: 98, y: 80))
        p.addCurve(to: CGPoint(x: 68, y: 54), control1: CGPoint(x: 78, y: 76), control2: CGPoint(x: 58, y: 66))
        p.closeSubpath()
        return p
    }
}
