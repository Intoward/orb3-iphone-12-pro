import SwiftUI

struct SessionView: View {
    @EnvironmentObject private var engine: SLAMEngine
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var showFullMap = false
    @State private var shareItems: [URL] = []
    @State private var showShare = false
    @State private var exporting = false
    @State private var celebration: String?
    @State private var lastLoopCount = 0
    @State private var lastImuInit = false

    var body: some View {
        ZStack {
            Theme.night.ignoresSafeArea()

            if showFullMap {
                MapView(model: engine.map)
                    .ignoresSafeArea()
                    .transition(.opacity)
            } else {
                CameraPreview(session: engine.capture.session,
                              keypoints: engine.keypoints,
                              imageSize: engine.processingSize,
                              showKeypoints: settings.showKeypoints)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }

            VStack(spacing: 12) {
                hud
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    mascotHint
                    Spacer(minLength: 8)
                    if !showFullMap { miniMap }
                }
                controls
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 10)

            if case .failed(let message) = engine.phase {
                failure(message)
            }
        }
        .statusBarHidden()
        .task {
            await engine.start(mode: settings.mode, settings: settings)
        }
        .onChange(of: engine.stats.loopClosures) { _, count in
            if count > lastLoopCount { celebrate("loop closed! map tidied up ✦") }
            lastLoopCount = count
        }
        .onChange(of: engine.stats.mapMerges) { old, new in
            if new > old { celebrate("found an old map & merged it! ✦") }
        }
        .onChange(of: engine.status.imuInitialized) { _, ready in
            if ready && !lastImuInit { celebrate("IMU ready → real-world scale! ✦") }
            lastImuInit = ready
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: shareItems)
        }
    }

    // MARK: HUD

    private var hud: some View {
        Y2KWindow(title: "tracking.exe · \(engine.mode.title)", accent: stateColor, translucent: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Circle().fill(stateColor).frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Theme.ink, lineWidth: 1.5))
                    Text(stateTitle)
                        .font(Theme.rounded(15, .heavy))
                    Text(stateKana)
                        .font(Theme.kana(12))
                        .opacity(0.8)
                    Spacer()
                    if engine.mode.usesIMU {
                        Chip(text: engine.status.imuInitialized ? "IMU ✓ metric" : "IMU init…",
                             color: engine.status.imuInitialized ? Theme.mint : Theme.butter)
                    }
                    if engine.thermalState == .serious || engine.thermalState == .critical {
                        Chip(text: "hot!", color: Theme.hotPink)
                    }
                }
                HStack(spacing: 0) {
                    stat("fps", String(format: "%.0f", engine.status.fps))
                    stat("ms", String(format: "%.0f", engine.status.trackMilliseconds))
                    stat("kf", "\(engine.stats.keyFrames)")
                    stat("pts", compact(engine.stats.mapPoints))
                    stat("match", "\(engine.status.trackedPoints)")
                    if engine.stats.maps > 1 || engine.stats.loopClosures > 0 {
                        stat("loops", "\(engine.stats.loopClosures)")
                    }
                    if engine.stats.maps > 1 {
                        stat("maps", "\(engine.stats.maps)")
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(Theme.mono(16, .bold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(Theme.mono(9, .medium)).opacity(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private func compact(_ n: Int) -> String {
        n >= 10_000 ? String(format: "%.1fk", Double(n) / 1000) : "\(n)"
    }

    // MARK: Mascot

    private var mascotHint: some View {
        HStack(alignment: .center, spacing: 4) {
            ToastMascot(mood: mood, size: 78)
            SpeechBubble(text: hint, fill: Theme.cream)
                .frame(maxWidth: 210, alignment: .leading)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: hint)
    }

    private var mood: ToastMascot.Mood {
        if celebration != nil { return .excited }
        switch engine.phase {
        case .idle, .stopping: return .sleepy
        case .failed: return .worried
        case .starting: return .curious
        case .running: break
        }
        switch engine.status.state {
        case .ok, .okKLT: return .happy
        case .recentlyLost, .lost: return .worried
        default: return .curious
        }
    }

    private var hint: String {
        if let celebration { return celebration }
        switch engine.phase {
        case .starting: return "warming up the camera…"
        case .stopping: return "saving crumbs… bye bye!"
        case .failed: return "something went wrong (>_<)"
        case .idle: return "zzz…"
        case .running: break
        }
        switch engine.status.state {
        case .ok, .okKLT:
            if engine.mode.usesIMU && !engine.status.imuInitialized { return "keep moving gently so the IMU can calibrate ✧" }
            return "mapping! move smoothly & revisit places for loop closures ✦"
        case .recentlyLost: return "whoa, too fast! slow down & look back ✧"
        case .lost: return "I'm lost (>_<) go back to a mapped spot, or tap ↺"
        default: return engine.mode.initHint
        }
    }

    private func celebrate(_ message: String) {
        celebration = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if celebration == message { celebration = nil }
        }
    }

    // MARK: Map

    private var miniMap: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) { showFullMap = true }
        } label: {
            Y2KWindow(title: "map.exe", accent: Theme.mint, compact: true) {
                MapView(model: engine.map, interactive: false)
                    .frame(width: 118, height: 150)
                    .allowsHitTesting(false)
            }
            .frame(width: 122)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the map full screen")
    }

    // MARK: Controls

    private var controls: some View {
        HStack(spacing: 14) {
            Button {
                Task {
                    await engine.stop()
                    dismiss()
                }
            } label: { IconBubble(symbol: "xmark", fill: Theme.strawberry) }
                .accessibilityLabel("Stop and go back")

            Button { engine.resetMap() } label: { IconBubble(symbol: "arrow.counterclockwise", fill: Theme.butter) }
                .accessibilityLabel("Reset the map")

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.25)) { showFullMap.toggle() }
            } label: { IconBubble(symbol: showFullMap ? "camera.fill" : "map.fill", fill: Theme.mint) }
                .accessibilityLabel(showFullMap ? "Show the camera" : "Show the map")

            Button {
                exporting = true
                Task {
                    let urls = await engine.exportFiles()
                    exporting = false
                    if !urls.isEmpty {
                        shareItems = urls
                        showShare = true
                    }
                }
            } label: {
                IconBubble(symbol: exporting ? "hourglass" : "square.and.arrow.up", fill: Theme.lavender)
            }
            .disabled(exporting || engine.phase != .running)
            .accessibilityLabel("Export the map and trajectory")
        }
    }

    // MARK: Failure

    private func failure(_ message: String) -> some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            Y2KWindow(title: "error.exe", accent: Theme.hotPink) {
                VStack(spacing: 14) {
                    ToastMascot(mood: .worried, size: 110)
                    Text(message)
                        .font(Theme.rounded(15, .semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                    Button("Back to the kitchen") {
                        Task {
                            await engine.stop()
                            dismiss()
                        }
                    }
                    .buttonStyle(BubbleButtonStyle(fill: Theme.hotPink))
                }
                .padding(18)
                .frame(maxWidth: .infinity)
            }
            .padding(28)
        }
    }

    // MARK: State styling

    private var stateColor: Color {
        if engine.phase != .running { return Theme.lavender }
        switch engine.status.state {
        case .ok, .okKLT: return Theme.mint
        case .recentlyLost: return Theme.butter
        case .lost: return Theme.hotPink
        default: return Theme.sky
        }
    }

    private var stateTitle: String {
        switch engine.phase {
        case .starting: return "starting"
        case .stopping: return "stopping"
        case .failed: return "error"
        case .idle: return "idle"
        case .running: break
        }
        switch engine.status.state {
        case .systemNotReady: return "getting ready"
        case .noImagesYet: return "waiting"
        case .notInitialized: return "initializing"
        case .ok, .okKLT: return "tracking"
        case .recentlyLost: return "recently lost"
        case .lost: return "lost"
        @unknown default: return "…"
        }
    }

    private var stateKana: String {
        guard engine.phase == .running else { return "じゅんびちゅう" }
        switch engine.status.state {
        case .ok, .okKLT: return "ついせきちゅう"
        case .recentlyLost, .lost: return "まいご"
        case .notInitialized: return "しょきか"
        default: return "まってね"
        }
    }
}

/// UIActivityViewController wrapper for exporting files.
struct ShareSheet: UIViewControllerRepresentable {
    var items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
