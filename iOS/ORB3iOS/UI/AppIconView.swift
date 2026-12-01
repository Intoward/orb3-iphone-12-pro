import SwiftUI

/// The app icon: Tosuto-chan on a strawberry-milk Y2K backdrop. Rendered to PNG by
/// Tools/IconRenderer/render.sh (macOS) and also usable as an in-app view.
struct AppIconView: View {
    var size: CGFloat = 1024
    var mood: ToastMascot.Mood = .happy

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xFFC8D7), Color(hex: 0xFFE9F0), Color(hex: 0xDCCFFF)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            GridPattern(spacing: size / 14)
                .stroke(Color.white.opacity(0.55), lineWidth: size / 400)
            Circle()
                .fill(Color.white.opacity(0.55))
                .frame(width: size * 0.78, height: size * 0.78)
                .blur(radius: size * 0.04)
            ForEach(Array(sparkles.enumerated()), id: \.offset) { _, s in
                Sparkle()
                    .fill(s.color)
                    .frame(width: size * s.r, height: size * s.r)
                    .position(x: size * s.x, y: size * s.y)
            }
            ToastMascot(mood: mood, size: size * 0.8, animated: false)
                .offset(y: size * 0.03)
        }
        .frame(width: size, height: size)
        .clipped()
    }

    private var sparkles: [(x: CGFloat, y: CGFloat, r: CGFloat, color: Color)] {
        [
            (0.14, 0.16, 0.09, Color(hex: 0xFF6FA3)),
            (0.86, 0.13, 0.07, Color(hex: 0xFFE08A)),
            (0.90, 0.72, 0.08, Color(hex: 0xA8E6CF)),
            (0.10, 0.80, 0.06, Color(hex: 0xC9B8FF)),
            (0.80, 0.90, 0.045, Color.white),
        ]
    }
}
