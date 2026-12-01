// Renders the app icon and a mascot mood sheet with the app's own SwiftUI drawing code.
// Run Tools/IconRenderer/render.sh on a Mac (macOS 13+, Command Line Tools are enough).

import AppKit
import SwiftUI

@main
struct IconRenderer {
    @MainActor
    static func main() throws {
        let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."

        // App icon: 1024x1024, opaque (iOS icons must not have an alpha channel).
        try writePNG(AppIconView(size: 1024), size: CGSize(width: 1024, height: 1024), opaque: true,
                     to: "\(out)/AppIcon-1024.png")

        // Mood sheet for the README.
        let moods: [ToastMascot.Mood] = [.sleepy, .curious, .happy, .worried, .excited]
        let sheet = HStack(spacing: 24) {
            ForEach(Array(moods.enumerated()), id: \.offset) { _, mood in
                ToastMascot(mood: mood, size: 200, animated: false)
            }
        }
        .padding(24)
        try writePNG(sheet, size: CGSize(width: 5 * 200 + 4 * 24 + 48, height: 248), opaque: false,
                     to: "\(out)/mascot-moods.png")
        print("wrote \(out)/AppIcon-1024.png and \(out)/mascot-moods.png")
    }

    @MainActor
    static func writePNG<V: View>(_ view: V, size: CGSize, opaque: Bool, to path: String) throws {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 1
        guard let image = renderer.cgImage else { throw NSError(domain: "render", code: 1) }

        var output = image
        if opaque {
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
                throw NSError(domain: "render", code: 2)
            }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            output = ctx.makeImage()!
        }
        let rep = NSBitmapImageRep(cgImage: output)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw NSError(domain: "render", code: 3) }
        try data.write(to: URL(fileURLWithPath: path))
    }
}
