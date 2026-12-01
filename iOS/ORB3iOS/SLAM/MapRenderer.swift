import MetalKit
import simd

/// Draws the ORB-SLAM3 map (points coloured by height, keyframe trajectory, current camera
/// frustum and a floor grid) with an orbit camera.
final class MapRenderer: NSObject, MTKViewDelegate {
    struct Uniforms {
        var viewProjection: simd_float4x4
        var worldToRender: simd_float4x4
        var up: SIMD4<Float>
        var heightRange: SIMD2<Float>
        var pointSize: Float
        var time: Float
    }

    /// Matches `LineVertex` in MapShaders (packed float3 + packed float4, 28 bytes).
    struct LineVertex {
        var x, y, z: Float
        var r, g, b, a: Float
        init(_ p: SIMD3<Float>, _ c: SIMD4<Float>) {
            x = p.x; y = p.y; z = p.z
            r = c.x; g = c.y; b = c.z; a = c.w
        }
    }

    private enum Palette {
        static let trajectory = SIMD4<Float>(1.00, 0.88, 0.54, 1.0)   // butter
        static let keyframe = SIMD4<Float>(1.00, 0.88, 0.54, 0.55)
        static let camera = SIMD4<Float>(1.00, 0.44, 0.64, 1.0)       // hot pink
        static let grid = SIMD4<Float>(0.79, 0.72, 1.00, 0.16)        // lavender, faint
        static let gridAxis = SIMD4<Float>(0.79, 0.72, 1.00, 0.35)
    }

    private let device: MTLDevice
    let queue: MTLCommandQueue
    private let pointPipeline: MTLRenderPipelineState
    private let linePipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let model: MapModel
    private let startTime = CACurrentMediaTime()

    private var pointBuffer: MTLBuffer?
    private var pointCount = 0
    private var uploadedMapVersion = -1
    private var keyframes: [simd_float4x4] = []

    // Scene statistics (world space), refreshed on upload.
    private var centroid = SIMD3<Float>(0, 0, 0)
    private var radius: Float = 1
    private var heightRange = SIMD2<Float>(-1, 1)

    // Orbit camera, in render space (y up).
    var yaw: Float = 0.6
    var pitch: Float = 0.55
    var distance: Float = 3
    var target = SIMD3<Float>(0, 0, 0)
    /// Keep the target on the phone's current position.
    var follow = true
    private var autoDistance = true
    var pointSize: Float = 2.2

    init?(view: MTKView, model: MapModel) {
        guard let device = view.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        self.model = model

        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.clearColor = MTLClearColor(red: 0.137, green: 0.106, blue: 0.200, alpha: 1)
        view.preferredFramesPerSecond = 30   // leave the CPU/GPU budget to SLAM
        view.sampleCount = 1

        do {
            let library = try device.makeLibrary(source: MapShaders.source, options: nil)
            func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: vertex)
                d.fragmentFunction = library.makeFunction(name: fragment)
                d.colorAttachments[0].pixelFormat = view.colorPixelFormat
                d.colorAttachments[0].isBlendingEnabled = true
                d.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
                d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                d.colorAttachments[0].sourceAlphaBlendFactor = .one
                d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
                d.depthAttachmentPixelFormat = view.depthStencilPixelFormat
                return try device.makeRenderPipelineState(descriptor: d)
            }
            pointPipeline = try pipeline("point_vertex", "point_fragment")
            linePipeline = try pipeline("line_vertex", "line_fragment")
        } catch {
            print("MapRenderer: shader setup failed: \(error)")
            return nil
        }

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth) else { return nil }
        self.depthState = depthState
        super.init()
    }

    // MARK: Interaction

    func orbit(dx: Float, dy: Float) {
        yaw -= dx * 0.008
        pitch = min(max(pitch + dy * 0.008, -1.45), 1.45)
    }

    func zoom(by scale: Float) {
        autoDistance = false
        distance = min(max(distance / max(scale, 0.01), 0.05), 500)
    }

    func pan(dx: Float, dy: Float) {
        follow = false
        let (right, up) = screenAxes()
        let k = distance * 0.0018
        target += (-dx * right + dy * up) * k
    }

    func resetView() {
        follow = true
        autoDistance = true
        yaw = 0.6
        pitch = 0.55
    }

    private func screenAxes() -> (SIMD3<Float>, SIMD3<Float>) {
        let forward = -SIMD3<Float>(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
        let right = simd_normalize(simd_cross(forward, SIMD3<Float>(0, 1, 0)))
        let up = simd_cross(right, forward)
        return (right, up)
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commands = queue.makeCommandBuffer() else { return }
        #if canImport(UIKit)
        let scale = Float(view.contentScaleFactor)
        #else
        let scale = Float(view.window?.backingScaleFactor ?? 2)
        #endif
        render(into: pass, commandBuffer: commands, drawableSize: view.drawableSize, contentScale: scale)
        commands.present(drawable)
        commands.commit()
    }

    /// Encodes one frame into `pass` (also used for offscreen rendering in tests).
    func render(into pass: MTLRenderPassDescriptor, commandBuffer commands: MTLCommandBuffer,
                drawableSize size: CGSize, contentScale scale: Float) {
        let contents = model.read()
        if contents.mapVersion != uploadedMapVersion {
            upload(contents)
        }

        let worldToRender = Self.alignUp(contents.up)
        let toRender = { (p: SIMD3<Float>) -> SIMD3<Float> in
            let r = worldToRender * SIMD4<Float>(p, 1)
            return SIMD3(r.x, r.y, r.z)
        }

        // Camera target / distance: keep both the phone and the map in view.
        let cameraCentre = contents.cameraPose.map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) }
        if follow {
            let focus = cameraCentre.map { pointCount > 0 ? simd_mix(centroid, $0, SIMD3(repeating: 0.4)) : $0 } ?? centroid
            target = simd_mix(target, toRender(focus), SIMD3(repeating: 0.12))
        }
        if autoDistance {
            let span = max(radius, cameraCentre.map { simd_distance($0, centroid) } ?? 0)
            let goal = max(0.6, span * 2.6)
            distance += (goal - distance) * 0.08
        }

        let aspect = Float(size.width / max(size.height, 1))
        let eye = target + distance * SIMD3<Float>(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
        let viewMatrix = Self.lookAt(eye: eye, target: target, up: SIMD3(0, 1, 0))
        let projection = Self.perspective(fovY: 55 * .pi / 180, aspect: aspect, near: max(0.005, distance * 0.01), far: max(100, distance * 50))
        var uniforms = Uniforms(
            viewProjection: projection * viewMatrix,
            worldToRender: worldToRender,
            up: SIMD4<Float>(contents.up, 0),
            heightRange: heightRange,
            pointSize: pointSize * scale,
            time: Float(CACurrentMediaTime() - startTime)
        )

        let lines = lineVertices(contents: contents)

        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setDepthStencilState(depthState)

        if !lines.isEmpty {
            encoder.setRenderPipelineState(linePipeline)
            let byteCount = lines.count * MemoryLayout<LineVertex>.stride
            if byteCount <= 4096 {
                lines.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: byteCount, index: 0) }
            } else if let buffer = lines.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: byteCount) }) {
                encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            }
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: lines.count)
        }

        if let pointBuffer, pointCount > 0 {
            encoder.setRenderPipelineState(pointPipeline)
            encoder.setVertexBuffer(pointBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: pointCount)
        }

        encoder.endEncoding()
    }

    // MARK: Geometry

    private func upload(_ contents: MapModel.Contents) {
        uploadedMapVersion = contents.mapVersion
        keyframes = contents.keyframes
        let floats = contents.points
        pointCount = floats.count / 3
        guard pointCount > 0 else {
            pointBuffer = nil
            return
        }
        pointBuffer = floats.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: pointCount * 12) }

        // Robust centre/extent: mean and RMS spread, plus a height range along "up".
        var sum = SIMD3<Float>(repeating: 0)
        for i in 0..<pointCount { sum += SIMD3(floats[3 * i], floats[3 * i + 1], floats[3 * i + 2]) }
        let mean = sum / Float(pointCount)
        var spread: Float = 0
        var heightSum: Float = 0
        var heightSq: Float = 0
        let up = contents.up
        for i in 0..<pointCount {
            let p = SIMD3(floats[3 * i], floats[3 * i + 1], floats[3 * i + 2])
            spread += simd_length_squared(p - mean)
            let h = simd_dot(p, up)
            heightSum += h
            heightSq += h * h
        }
        centroid = mean
        radius = max(0.3, sqrt(spread / Float(pointCount)))
        let hMean = heightSum / Float(pointCount)
        let hStd = sqrt(max(0, heightSq / Float(pointCount) - hMean * hMean))
        heightRange = SIMD2(hMean - 1.8 * hStd, hMean + 1.8 * hStd)
    }

    private func lineVertices(contents: MapModel.Contents) -> [LineVertex] {
        var v: [LineVertex] = []
        let up = contents.up
        let (ax, az) = Self.planeAxes(up: up)

        // Floor grid under the map.
        let floorCenter = centroid - (simd_dot(centroid, up) - heightRange.x) * up
        let step = Self.niceStep(radius / 3)
        let n = 8
        for i in -n...n {
            let color = i == 0 ? Palette.gridAxis : Palette.grid
            let o = Float(i) * step
            v.append(LineVertex(floorCenter + o * ax - Float(n) * step * az, color))
            v.append(LineVertex(floorCenter + o * ax + Float(n) * step * az, color))
            v.append(LineVertex(floorCenter + o * az - Float(n) * step * ax, color))
            v.append(LineVertex(floorCenter + o * az + Float(n) * step * ax, color))
        }

        // Keyframe trajectory.
        let centres = keyframes.map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) }
        if centres.count > 1 {
            for i in 1..<centres.count {
                v.append(LineVertex(centres[i - 1], Palette.trajectory))
                v.append(LineVertex(centres[i], Palette.trajectory))
            }
        }
        // Small ticks marking each keyframe's viewing direction.
        let tick = max(0.02, radius * 0.04)
        for kf in keyframes {
            let c = SIMD3(kf.columns.3.x, kf.columns.3.y, kf.columns.3.z)
            let z = SIMD3(kf.columns.2.x, kf.columns.2.y, kf.columns.2.z)
            v.append(LineVertex(c, Palette.keyframe))
            v.append(LineVertex(c + z * tick, Palette.keyframe))
        }

        // Current camera frustum (native landscape image: 4:3).
        if let pose = contents.cameraPose {
            let s = max(0.05, radius * 0.12)
            let o = SIMD3(pose.columns.3.x, pose.columns.3.y, pose.columns.3.z)
            let unitCorners: [SIMD3<Float>] = [
                SIMD3(-0.66, -0.5, 1), SIMD3(0.66, -0.5, 1), SIMD3(0.66, 0.5, 1), SIMD3(-0.66, 0.5, 1),
            ]
            let corners: [SIMD3<Float>] = unitCorners.map { c in
                let w = pose * SIMD4<Float>(c * s, 1)
                return SIMD3(w.x, w.y, w.z)
            }
            for i in 0..<4 {
                v.append(LineVertex(o, Palette.camera))
                v.append(LineVertex(corners[i], Palette.camera))
                v.append(LineVertex(corners[i], Palette.camera))
                v.append(LineVertex(corners[(i + 1) % 4], Palette.camera))
            }
        }
        return v
    }

    // MARK: Math

    /// Two unit vectors spanning the plane perpendicular to `up`.
    static func planeAxes(up: SIMD3<Float>) -> (SIMD3<Float>, SIMD3<Float>) {
        let reference: SIMD3<Float> = abs(up.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0)
        let x = simd_normalize(simd_cross(up, reference))
        let z = simd_cross(x, up)
        return (x, z)
    }

    /// Rotation mapping world `up` to render +Y.
    static func alignUp(_ up: SIMD3<Float>) -> simd_float4x4 {
        let (x, z) = planeAxes(up: up)
        // Rows are the render axes expressed in world coordinates.
        let rows = simd_float3x3(rows: [x, up, z])
        return simd_float4x4(
            SIMD4(rows.columns.0, 0),
            SIMD4(rows.columns.1, 0),
            SIMD4(rows.columns.2, 0),
            SIMD4(0, 0, 0, 1)
        )
    }

    static func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let f = simd_normalize(target - eye)
        let s = simd_normalize(simd_cross(f, up))
        let u = simd_cross(s, f)
        return simd_float4x4(
            SIMD4(s.x, u.x, -f.x, 0),
            SIMD4(s.y, u.y, -f.y, 0),
            SIMD4(s.z, u.z, -f.z, 0),
            SIMD4(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)
        )
    }

    /// Right-handed perspective projection with Metal's [0, 1] clip depth.
    static func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> simd_float4x4 {
        let y = 1 / tan(fovY / 2)
        let x = y / aspect
        let z = far / (near - far)
        return simd_float4x4(
            SIMD4(x, 0, 0, 0),
            SIMD4(0, y, 0, 0),
            SIMD4(0, 0, z, -1),
            SIMD4(0, 0, z * near, 0)
        )
    }

    static func niceStep(_ raw: Float) -> Float {
        guard raw > 0 else { return 0.1 }
        let exponent = floor(log10(raw))
        let base = pow(10, exponent)
        let m = raw / base
        let nice: Float = m < 1.5 ? 1 : (m < 3.5 ? 2 : (m < 7.5 ? 5 : 10))
        return nice * base
    }
}
