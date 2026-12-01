// render_map — renders a map exported by the host test (PLY + TUM keyframes) with the app's
// Metal MapRenderer into a PNG, to check the shaders and camera maths without a phone.
//
//   swiftc -O -o render_map Tools/HostTest/render_map/main.swift iOS/ORB3iOS/SLAM/{MapModel,MapShaders,MapRenderer}.swift
//   ./render_map map.ply keyframes_tum.txt out.png

import AppKit
import MetalKit
import simd

func readPLY(_ path: String) -> [Float] {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
    var floats: [Float] = []
    var inBody = false
    for line in text.split(separator: "\n") {
        if !inBody {
            if line == "end_header" { inBody = true }
            continue
        }
        let f = line.split(separator: " ")
        // Pink vertices are map points; keyframe centres (mint) are drawn from the trajectory.
        guard f.count >= 6, f[3] == "255" else { continue }
        floats.append(contentsOf: f[0..<3].compactMap { Float($0) })
    }
    return floats
}

func readTUM(_ path: String) -> [simd_float4x4] {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
    return text.split(separator: "\n").compactMap { line in
        if line.hasPrefix("#") { return nil }
        let v = line.split(separator: " ").compactMap { Float($0) }
        guard v.count == 8 else { return nil }
        let q = simd_quatf(ix: v[4], iy: v[5], iz: v[6], r: v[7])
        var m = simd_float4x4(q)
        m.columns.3 = SIMD4(v[1], v[2], v[3], 1)
        return m
    }
}

let args = CommandLine.arguments
guard args.count == 4 else {
    print("usage: render_map <map.ply> <keyframes_tum.txt> <out.png>")
    exit(2)
}

let model = MapModel()
let keyframes = readTUM(args[2])
model.setMap(points: readPLY(args[1]), keyframes: keyframes)
// TUM's first camera looks roughly horizontally, so "up" is the camera's -y.
model.setPose(keyframes.last, up: SIMD3(0, -1, 0))

let width = 780, height = 1020
let view = MTKView(frame: CGRect(x: 0, y: 0, width: width, height: height), device: MTLCreateSystemDefaultDevice())
guard let renderer = MapRenderer(view: view, model: model), let device = view.device else {
    print("renderer init failed")
    exit(1)
}
renderer.yaw = 0.9
renderer.pitch = 0.5

func texture(_ format: MTLPixelFormat, usage: MTLTextureUsage) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
    d.usage = usage
    d.storageMode = format == .depth32Float ? .private : .shared
    return device.makeTexture(descriptor: d)!
}
let color = texture(.bgra8Unorm, usage: [.renderTarget, .shaderRead])
let depth = texture(.depth32Float, usage: [.renderTarget])

// Run a few frames so the follow/auto-zoom easing settles.
for _ in 0..<90 {
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = color
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.colorAttachments[0].clearColor = view.clearColor
    pass.depthAttachment.texture = depth
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    let commands = renderer.queue.makeCommandBuffer()!
    renderer.render(into: pass, commandBuffer: commands, drawableSize: CGSize(width: width, height: height), contentScale: 2)
    commands.commit()
    commands.waitUntilCompleted()
}

var bytes = [UInt8](repeating: 0, count: width * height * 4)
color.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
print("points \(model.read().points.count / 3), keyframes \(keyframes.count) -> \(args[3])")
