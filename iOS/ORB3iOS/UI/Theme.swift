import SwiftUI

/// Japanese Y2K / lo-fi palette: strawberry milk, lavender, melon soda, butter and syrup.
enum Theme {
    static let cream = Color(hex: 0xFFF6E9)
    static let milk = Color(hex: 0xFFE4EC)
    static let strawberry = Color(hex: 0xFFB5C8)
    static let hotPink = Color(hex: 0xFF6FA3)
    static let lavender = Color(hex: 0xC9B8FF)
    static let mint = Color(hex: 0xA8E6CF)
    static let sky = Color(hex: 0xB8E1FF)
    static let butter = Color(hex: 0xFFE08A)
    static let crust = Color(hex: 0xD98A45)
    static let toast = Color(hex: 0xF5C27A)
    static let syrup = Color(hex: 0x5B3A29)      // outline / ink
    static let night = Color(hex: 0x231B33)      // map background

    static let ink = syrup

    /// Rounded system font for UI copy.
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Monospaced "terminal" font for numbers and window titles.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// Hiragino Maru Gothic (rounded Japanese), falling back to the rounded system font.
    static func kana(_ size: CGFloat) -> Font {
        #if canImport(UIKit)
        if UIFont(name: "HiraMaruProN-W4", size: size) != nil {
            return .custom("HiraMaruProN-W4", size: size)
        }
        #elseif canImport(AppKit)
        if NSFont(name: "HiraMaruProN-W4", size: size) != nil {  // icon/banner renderer on macOS
            return .custom("HiraMaruProN-W4", size: size)
        }
        #endif
        return rounded(size, .medium)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - Backgrounds

/// Pastel gradient with a lo-fi grid, scattered sparkles and faint scanlines.
struct DreamyBackground: View {
    var animate = true
    @State private var drift = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.milk, Theme.cream, Color(hex: 0xEDE6FF)],
                           startPoint: .top, endPoint: .bottom)

            GridPattern(spacing: 28)
                .stroke(Theme.lavender.opacity(0.28), lineWidth: 1)

            SparkleField(count: 14, seed: 7)
                .offset(y: drift ? -6 : 6)
                .animation(animate ? .easeInOut(duration: 3.2).repeatForever(autoreverses: true) : nil, value: drift)

            Scanlines()
                .opacity(0.05)
        }
        .ignoresSafeArea()
        .onAppear { drift = true }
    }
}

struct GridPattern: Shape {
    var spacing: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x: CGFloat = 0
        while x <= rect.maxX {
            p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: rect.maxY))
            x += spacing
        }
        var y: CGFloat = 0
        while y <= rect.maxY {
            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: rect.maxX, y: y))
            y += spacing
        }
        return p
    }
}

struct Scanlines: View {
    var body: some View {
        Canvas { context, size in
            var y: CGFloat = 0
            while y < size.height {
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(Theme.syrup))
                y += 3
            }
        }
        .allowsHitTesting(false)
    }
}

/// Deterministic scatter of four-point stars.
struct SparkleField: View {
    var count: Int
    var seed: UInt64
    var colors: [Color] = [Theme.hotPink, Theme.lavender, Theme.butter, Theme.mint, .white]

    private struct Item {
        let x, y, size: CGFloat
    }

    private var items: [Item] {
        var rng = SeededRandom(seed: seed)
        return (0..<count).map { _ in
            Item(x: CGFloat(rng.next()), y: CGFloat(rng.next()), size: 8 + CGFloat(rng.next()) * 14)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let layout = items
            ForEach(0..<layout.count, id: \.self) { i in
                Sparkle()
                    .fill(colors[i % colors.count])
                    .frame(width: layout[i].size, height: layout[i].size)
                    .position(x: layout[i].x * geo.size.width, y: layout[i].y * geo.size.height)
                    .opacity(0.75)
            }
        }
        .allowsHitTesting(false)
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double((state >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
    }
}

/// Four-pointed Y2K sparkle ✦.
struct Sparkle: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let k = r * 0.18
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - k, y: c.y - k))
        p.closeSubpath()
        return p
    }
}

// MARK: - Components

/// A retro desktop window: title bar with "traffic light" dots and a hard sticker shadow.
struct Y2KWindow<Content: View>: View {
    var title: String
    var accent: Color = Theme.strawberry
    var translucent = false
    /// Smaller title bar for tiny windows (one dot, no sparkle).
    var compact = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: compact ? 4 : 6) {
                dot(Theme.hotPink)
                if !compact {
                    dot(Theme.butter)
                    dot(Theme.mint)
                }
                Text(title)
                    .font(Theme.mono(compact ? 10 : 11, .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .padding(.leading, compact ? 2 : 4)
                Spacer(minLength: 0)
                if !compact {
                    Text("✦").font(.system(size: 11)).foregroundStyle(Theme.ink.opacity(0.7))
                }
            }
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 5 : 6)
            .background(accent)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 2) }

            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(translucent ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Theme.cream))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.ink, lineWidth: 2))
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.ink)
                .offset(x: 4, y: 4)
        )
    }

    private func dot(_ color: Color) -> some View {
        // Outlined so the dot stays visible when it matches the title-bar colour.
        Circle().fill(color)
            .overlay(Circle().stroke(Theme.ink.opacity(0.55), lineWidth: 1))
            .frame(width: 9, height: 9)
    }
}

/// Chunky glossy pill button with a sticker shadow.
struct BubbleButtonStyle: ButtonStyle {
    var fill: Color = Theme.hotPink
    var textColor: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.rounded(17, .heavy))
            .foregroundStyle(textColor)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(
                ZStack {
                    Capsule().fill(fill)
                    Capsule()
                        .fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0)],
                                             startPoint: .top, endPoint: .center))
                        .padding(3)
                }
            )
            .overlay(Capsule().stroke(Theme.ink, lineWidth: 2.5))
            .background(Capsule().fill(Theme.ink).offset(x: configuration.isPressed ? 1 : 4, y: configuration.isPressed ? 1 : 4))
            .offset(x: configuration.isPressed ? 3 : 0, y: configuration.isPressed ? 3 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Round icon button used on top of the camera.
struct IconBubble: View {
    var symbol: String
    var fill: Color = Theme.cream
    var size: CGFloat = 52

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(Theme.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(fill))
            .overlay(Circle().stroke(Theme.ink, lineWidth: 2.5))
            .background(Circle().fill(Theme.ink).offset(x: 3, y: 3))
    }
}

/// Small rounded tag, e.g. "metric" or "LiDAR".
struct Chip: View {
    var text: String
    var color: Color = Theme.butter
    var body: some View {
        Text(text)
            .font(Theme.mono(10, .bold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color))
            .overlay(Capsule().stroke(Theme.ink, lineWidth: 1.5))
    }
}
