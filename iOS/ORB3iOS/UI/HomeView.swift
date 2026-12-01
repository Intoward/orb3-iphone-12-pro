import SwiftUI

struct HomeView: View {
    var onStart: () -> Void

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @State private var showSettings = false
    @State private var showAbout = false

    private let hasLiDAR = DeviceCalibration.hasLiDAR

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {
                header
                hero
                modePicker
                startButton
                footer
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showAbout) { AboutView() }
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("トーストSLAM")
                    .font(Theme.kana(13))
                    .foregroundStyle(Theme.hotPink)
                Text("Toast SLAM")
                    .font(Theme.rounded(34, .black))
                    .foregroundStyle(Theme.ink)
                    .shadow(color: Theme.strawberry, radius: 0, x: 2, y: 2)
                Text("ORB-SLAM3 · iPhone 12 Pro edition")
                    .font(Theme.mono(11, .semibold))
                    .foregroundStyle(Theme.ink.opacity(0.7))
            }
            Spacer()
            Button { showAbout = true } label: { IconBubble(symbol: "info", fill: Theme.lavender, size: 42) }
                .accessibilityLabel("About and licenses")
            Button { showSettings = true } label: { IconBubble(symbol: "slider.horizontal.3", fill: Theme.butter, size: 42) }
                .accessibilityLabel("Settings")
        }
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 6) {
            ToastMascot(mood: mascotMood, size: 150)
            SpeechBubble(text: bubbleText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var modePicker: some View {
        Y2KWindow(title: "choose_flavor.exe", accent: Theme.lavender) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(SLAMMode.allCases) { mode in
                        ModeCard(mode: mode,
                                 selected: settings.mode == mode,
                                 available: !mode.usesLiDAR || hasLiDAR) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { settings.mode = mode }
                        }
                    }
                }
                Text(settings.mode.blurb)
                    .font(Theme.rounded(13, .medium))
                    .foregroundStyle(Theme.ink.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(nil, value: settings.mode)
            }
            .padding(12)
        }
    }

    private var startButton: some View {
        Button(action: onStart) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                Text("Start mapping")
                Text("いただきます").font(Theme.kana(13)).opacity(0.9)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(BubbleButtonStyle(fill: model.isReady ? Theme.hotPink : Theme.strawberry.opacity(0.7)))
        .disabled(!model.isReady)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Chip(text: "LiDAR \(hasLiDAR ? "✓" : "✗")", color: hasLiDAR ? Theme.mint : Theme.strawberry)
            Chip(text: "IMU 100 Hz", color: Theme.sky)
            Chip(text: "\(settings.resolution.width)×\(settings.resolution.height)", color: Theme.butter)
            Chip(text: "\(settings.features) ORB", color: Theme.lavender)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Mascot

    private var mascotMood: ToastMascot.Mood {
        switch model.vocabulary {
        case .loading: return .sleepy
        case .ready: return .happy
        case .failed: return .worried
        }
    }

    private var bubbleText: String {
        switch model.vocabulary {
        case .loading:
            return "warming up the griddle…\nloading the ORB vocabulary ✧"
        case .ready(let seconds):
            return "ready to map! pick a flavor ✦\n(vocab loaded in \(String(format: "%.1f", seconds)) s)"
        case .failed(let message):
            return "oh no (>_<)\n\(message)"
        }
    }
}

/// One of the four sensor modes.
struct ModeCard: View {
    var mode: SLAMMode
    var selected: Bool
    var available: Bool
    var action: () -> Void

    private var fill: Color {
        switch mode {
        case .mono: return Theme.sky
        case .monoInertial: return Theme.mint
        case .lidar: return Theme.strawberry
        case .lidarInertial: return Theme.butter
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 18, weight: .bold))
                    Spacer()
                    if selected {
                        Sparkle().fill(Theme.hotPink).frame(width: 16, height: 16)
                            .overlay(Sparkle().stroke(Theme.ink, lineWidth: 1).frame(width: 16, height: 16))
                    }
                }
                Text(mode.title)
                    .font(Theme.rounded(16, .heavy))
                Text(mode.japanese)
                    .font(Theme.kana(11))
                    .opacity(0.75)
                HStack(spacing: 4) {
                    if mode.usesLiDAR { Chip(text: "metric", color: .white) }
                    else if mode.usesIMU { Chip(text: "metric*", color: .white) }
                    else { Chip(text: "up-to-scale", color: .white) }
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.ink, lineWidth: selected ? 3 : 1.5))
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.ink)
                .offset(x: selected ? 4 : 2, y: selected ? 4 : 2))
            .scaleEffect(selected ? 1.02 : 1)
            .opacity(available ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .accessibilityLabel("\(mode.title) mode\(available ? "" : ", needs LiDAR")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Rounded speech bubble with a tail pointing left (towards the mascot).
struct SpeechBubble: View {
    var text: String
    var fill: Color = .white

    var body: some View {
        Text(text)
            .font(Theme.rounded(14, .semibold))
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(BubbleShape().fill(fill))
            .overlay(BubbleShape().stroke(Theme.ink, lineWidth: 2))
    }
}

struct BubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let tail: CGFloat = 10
        let body = CGRect(x: rect.minX + tail, y: rect.minY, width: rect.width - tail, height: rect.height)
        let bubble = Path(roundedRect: body, cornerRadius: 16, style: .continuous)
        let y = rect.midY
        var t = Path()
        t.move(to: CGPoint(x: body.minX + 2, y: y - 7))
        t.addLine(to: CGPoint(x: rect.minX, y: y + 2))
        t.addLine(to: CGPoint(x: body.minX + 2, y: y + 6))
        t.closeSubpath()
        return bubble.union(t)  // one outline, so the stroke doesn't cross the tail
    }
}
