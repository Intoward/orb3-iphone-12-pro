import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            DreamyBackground(animate: false)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    HStack {
                        Text("Settings")
                            .font(Theme.rounded(30, .black))
                            .foregroundStyle(Theme.ink)
                        Text("せってい").font(Theme.kana(13)).foregroundStyle(Theme.hotPink)
                        Spacer()
                        Button { dismiss() } label: { IconBubble(symbol: "checkmark", fill: Theme.mint, size: 42) }
                            .accessibilityLabel("Done")
                    }

                    Y2KWindow(title: "camera.cfg", accent: Theme.sky) {
                        VStack(alignment: .leading, spacing: 14) {
                            label("Processing size", "Bigger finds more detail, but tracking is slower.")
                            Picker("Processing size", selection: $settings.resolution) {
                                ForEach(ProcessingResolution.allCases) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.segmented)

                            label("Shutter limit", "Shorter exposures cut motion blur; images get noisier in dim rooms.")
                            Picker("Shutter limit", selection: $settings.shutterLimit) {
                                ForEach(AppSettings.shutterOptions, id: \.self) { Text("1/\($0) s").tag($0) }
                            }
                            .pickerStyle(.segmented)

                            Toggle(isOn: $settings.lockFocus) {
                                label("Lock focus while mapping", "Keeps the focal length constant (recommended).")
                            }
                        }
                        .padding(14)
                    }

                    Y2KWindow(title: "orb.cfg", accent: Theme.strawberry) {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                label("ORB features per frame", "More features: sturdier tracking, more CPU.")
                                Spacer()
                                Text("\(settings.features)").font(Theme.mono(17, .bold))
                            }
                            Slider(value: Binding(get: { Double(settings.features) },
                                                  set: { settings.features = Int($0 / 50) * 50 }),
                                   in: Double(AppSettings.featureRange.lowerBound)...Double(AppSettings.featureRange.upperBound))
                                .tint(Theme.hotPink)
                            Toggle(isOn: $settings.loopClosing) {
                                label("Loop closing & map merging", "Corrects drift when you revisit a place.")
                            }
                        }
                        .padding(14)
                    }

                    Y2KWindow(title: "display.cfg", accent: Theme.mint) {
                        VStack(alignment: .leading, spacing: 14) {
                            Toggle(isOn: $settings.showKeypoints) {
                                label("Show ORB keypoints", "Mint = matched to the map, pink = new.")
                            }
                        }
                        .padding(14)
                    }

                    Text("Changes apply to the next mapping session.")
                        .font(Theme.rounded(13, .medium))
                        .foregroundStyle(Theme.ink.opacity(0.7))

                    Button("Restore defaults") { settings.restoreDefaults() }
                        .buttonStyle(BubbleButtonStyle(fill: Theme.lavender, textColor: Theme.ink))
                }
                .padding(20)
            }
        }
        .tint(Theme.hotPink)
        .foregroundStyle(Theme.ink)
    }

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.rounded(15, .bold))
            Text(detail).font(Theme.rounded(12, .regular)).opacity(0.75)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
