import SwiftUI

/// README header banner, drawn with the app's own theme components and mascot.
struct BannerView: View {
    static let size = CGSize(width: 900, height: 340)

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.milk, Theme.cream, Color(hex: 0xEDE6FF)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            GridPattern(spacing: 26)
                .stroke(Theme.lavender.opacity(0.35), lineWidth: 1)
            SparkleField(count: 16, seed: 11)
            Scanlines().opacity(0.05)

            Y2KWindow(title: "toast_slam.exe", accent: Theme.strawberry) {
                HStack(spacing: 26) {
                    ToastMascot(mood: .happy, size: 200, animated: false)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("トーストSLAM ✦ ちいさな地図づくり")
                            .font(Theme.kana(18))
                            .foregroundStyle(Theme.hotPink)
                        Text("Toast SLAM")
                            .font(Theme.rounded(66, .black))
                            .foregroundStyle(Theme.ink)
                            .shadow(color: Theme.strawberry, radius: 0, x: 3, y: 3)
                        Text("ORB-SLAM3 live on the iPhone 12 Pro")
                            .font(Theme.mono(15, .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.8))
                        HStack(spacing: 8) {
                            Chip(text: "MONO", color: Theme.sky)
                            Chip(text: "MONO + IMU", color: Theme.mint)
                            Chip(text: "LiDAR", color: Theme.strawberry)
                            Chip(text: "LiDAR + IMU", color: Theme.butter)
                        }
                        .padding(.top, 4)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 10) {
                        sticker(Theme.hotPink, 46).offset(x: -18)
                        sticker(Theme.butter, 30)
                        sticker(Theme.mint, 38).offset(x: -26)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 18)
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 30)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private func sticker(_ color: Color, _ size: CGFloat) -> some View {
        Sparkle().fill(color)
            .overlay(Sparkle().stroke(Theme.ink, lineWidth: 2))
            .frame(width: size, height: size)
    }
}
