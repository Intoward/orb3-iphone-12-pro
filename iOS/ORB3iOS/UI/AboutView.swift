import SwiftUI

/// Credits, licences and the source-code offer required by the GPL.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showLicense = false

    static let sourceURL = URL(string: "https://github.com/Intoward/orb3-iphone-12-pro")!

    private struct Credit: Identifiable {
        let name: String
        let detail: String
        let license: String
        var id: String { name }
    }

    private let credits = [
        Credit(name: "ORB-SLAM3",
               detail: "C. Campos, R. Elvira, J. J. Gómez Rodríguez, J. M. M. Montiel, J. D. Tardós — University of Zaragoza",
               license: "GPL-3.0"),
        Credit(name: "DBoW2", detail: "Dorian Gálvez-López", license: "BSD-style"),
        Credit(name: "g2o", detail: "R. Kümmerle, G. Grisetti, H. Strasdat, K. Konolige, W. Burgard", license: "BSD"),
        Credit(name: "Sophus", detail: "Hauke Strasdat & contributors", license: "MIT"),
        Credit(name: "Eigen", detail: "Eigen contributors", license: "MPL-2.0"),
        Credit(name: "OpenCV", detail: "OpenCV team & contributors", license: "Apache-2.0"),
    ]

    var body: some View {
        ZStack {
            DreamyBackground(animate: false)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    HStack {
                        Spacer()
                        Button { dismiss() } label: { IconBubble(symbol: "xmark", fill: Theme.strawberry, size: 42) }
                            .accessibilityLabel("Close")
                    }

                    AppIconView(size: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(Theme.ink, lineWidth: 3))

                    VStack(spacing: 4) {
                        Text("Toast SLAM").font(Theme.rounded(30, .black)).foregroundStyle(Theme.ink)
                        Text("トーストちゃんと地図づくり").font(Theme.kana(13)).foregroundStyle(Theme.hotPink)
                        Text("version \(Self.version)").font(Theme.mono(11)).foregroundStyle(Theme.ink.opacity(0.7))
                    }

                    Y2KWindow(title: "readme.txt", accent: Theme.butter) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Real-time visual(-inertial) SLAM on the iPhone 12 Pro: ORB-SLAM3 running on the rear wide camera, the IMU and the LiDAR scanner. A personal, non-commercial project.")
                            Text("Copyright © 2026 ORB3 iPhone contributors. This app is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License version 3 or later.")
                            Text("It comes with ABSOLUTELY NO WARRANTY; see the license for details.")
                                .fontWeight(.bold)
                        }
                        .font(Theme.rounded(13, .medium))
                        .foregroundStyle(Theme.ink)
                        .padding(14)
                    }

                    HStack(spacing: 12) {
                        Link(destination: Self.sourceURL) {
                            Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                        .buttonStyle(BubbleButtonStyle(fill: Theme.hotPink))

                        Button { showLicense = true } label: {
                            Label("GPL-3.0", systemImage: "doc.text")
                        }
                        .buttonStyle(BubbleButtonStyle(fill: Theme.lavender, textColor: Theme.ink))
                    }

                    Y2KWindow(title: "credits.txt", accent: Theme.mint) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(credits) { credit in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(credit.name).font(Theme.rounded(15, .heavy))
                                        Spacer()
                                        Chip(text: credit.license, color: Theme.sky)
                                    }
                                    Text(credit.detail).font(Theme.rounded(12, .regular)).opacity(0.8)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Text("ORB-SLAM3 was modified for iOS (no Pangolin/Boost, binary vocabulary, thread QoS, bug fixes); see ThirdParty/ORB_SLAM3/IOS_CHANGES.md in the source.")
                                .font(Theme.rounded(11, .regular)).opacity(0.7)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(14)
                    }

                    Text("Tosuto-chan & app artwork: original, GPL-3.0 with the app.")
                        .font(Theme.rounded(11, .medium))
                        .foregroundStyle(Theme.ink.opacity(0.7))
                }
                .padding(20)
            }
        }
        .sheet(isPresented: $showLicense) { LicenseView() }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// Full text of the GPL, bundled with the app.
struct LicenseView: View {
    @Environment(\.dismiss) private var dismiss

    private var text: String {
        guard let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "The license text is missing from this build. See https://www.gnu.org/licenses/gpl-3.0.html"
        }
        return text
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .padding()
            }
            .background(Theme.cream)
            .navigationTitle("GNU GPL v3")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
