import Combine
import CoreMotion
import Foundation
import UIKit
import simd

/// What the UI shows about the current frame.
struct TrackingStatus: Equatable {
    var state: ORBTrackingState = .noImagesYet
    var fps: Double = 0
    var trackMilliseconds: Double = 0
    var keypoints = 0
    var trackedPoints = 0
    var droppedFrames = 0
    var imuInitialized = false
}

struct MapStats: Equatable {
    var mapId = -1
    var maps = 0
    var keyFrames = 0
    var mapPoints = 0
    var loopClosures = 0
    var mapMerges = 0
}

/// Runs the camera, the IMU and ORB-SLAM3. All SLAM work happens on `slamQueue`; published
/// properties are updated on the main queue.
final class SLAMEngine: ObservableObject {
    enum Phase: Equatable {
        case idle
        case starting
        case running
        case stopping
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var status = TrackingStatus()
    @Published private(set) var stats = MapStats()
    @Published private(set) var keypoints: [ORBKeypoint] = []
    @Published private(set) var thermalState = ProcessInfo.processInfo.thermalState
    @Published private(set) var processingSize = CGSize(width: 640, height: 480)
    @Published private(set) var cameraDescription = ""
    @Published private(set) var mode: SLAMMode = .mono

    let capture = CaptureManager()
    let map = MapModel()

    private let motion = MotionManager()
    private let slamQueue = DispatchQueue(label: "toast.slam", qos: .userInteractive)
    private let mapQueue = DispatchQueue(label: "toast.slam.map", qos: .utility)

    // Shared between queues.
    private let accepting = Locked(false)      // frames are being accepted
    private let busy = Locked(false)           // a frame is being tracked
    private let dropped = Locked(0)
    private let wantsKeypoints = Locked(true)

    // Confined to slamQueue.
    private var activeMode: SLAMMode = .mono
    private var activeCameraDescription = ""
    private var deviceDescription = ""
    private var bridge: ORBSlamBridge?
    private var config: ORBSessionConfig?
    private var settingsSnapshot: (features: Int, loopClosing: Bool, resolution: ProcessingResolution) = (1000, true, .vga)
    private var activeFormat: CaptureManager.ActiveFormat?
    private var lastFrameTime: Double?
    private var fpsEMA: Double = 0
    private var trackMsEMA: Double = 0
    private var lastPublish: CFTimeInterval = 0
    private var lastSnapshotRequest: CFTimeInterval = 0
    private let snapshotInFlight = Locked(false)
    private var upEstimate = SIMD3<Float>(0, -1, 0)
    private var upSamples = 0
    private var lastMapId = -1
    private var lastBigChange = 0
    private var lastImuInitialized = false
    private var thermalObserver: NSObjectProtocol?

    init() {
        // Set once: frames are gated by `accepting`, so the closure never needs to change (and
        // reassigning it while the capture queue reads it would be a data race).
        capture.onFrame = { [weak self] frame in self?.handle(frame) }
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.thermalState = ProcessInfo.processInfo.thermalState
        }
    }

    deinit {
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
    }

    var showKeypoints: Bool {
        get { wantsKeypoints.get() }
        set { wantsKeypoints.set(newValue) }
    }

    // MARK: - Lifecycle

    @MainActor
    func start(mode: SLAMMode, settings: AppSettings) async {
        guard phase == .idle || isFailed else { return }
        self.mode = mode
        phase = .starting
        status = TrackingStatus()
        stats = MapStats()
        keypoints = []
        map.clear()
        showKeypoints = settings.showKeypoints

        guard await CaptureManager.requestAccess() else {
            phase = .failed(CaptureError.permissionDenied.localizedDescription)
            return
        }
        guard ORBSlamBridge.vocabularyLoaded else {
            phase = .failed("The ORB vocabulary is still loading.")
            return
        }

        let resolution = settings.resolution
        let captureConfig = CaptureManager.Configuration(
            useLiDAR: mode.usesLiDAR,
            width: resolution.width,
            height: resolution.height,
            fps: 30,
            maxExposureSeconds: 1.0 / Double(settings.shutterLimit)
        )
        let format: CaptureManager.ActiveFormat
        do {
            format = try await capture.configure(captureConfig)
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }

        processingSize = CGSize(width: resolution.width, height: resolution.height)
        var description = "\(format.deviceName) · \(format.width)×\(format.height)"
        if let dw = format.depthWidth, let dh = format.depthHeight { description += " · depth \(dw)×\(dh)" }
        cameraDescription = description

        let features = settings.features
        let loopClosing = settings.loopClosing
        let device = "\(UIDevice.current.model) · \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        slamQueue.sync {
            self.deviceDescription = device
            self.activeMode = mode
            self.activeCameraDescription = description
            self.activeFormat = format
            self.settingsSnapshot = (features, loopClosing, resolution)
            self.bridge = nil
            self.config = nil
            self.lastFrameTime = nil
            self.fpsEMA = 0
            self.trackMsEMA = 0
            self.upEstimate = SIMD3<Float>(0, -1, 0)
            self.upSamples = 0
            self.lastMapId = -1
            self.lastBigChange = 0
            self.lastImuInitialized = false
        }
        dropped.set(0)
        busy.set(false)

        motion.start()  // always: the IMU also provides "up" for the map view
        accepting.set(true)
        capture.start()

        UIApplication.shared.isIdleTimerDisabled = true
        if settings.lockFocus {
            // Let autofocus settle on the scene, then freeze the focal length for SLAM.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self, self.phase == .starting || self.phase == .running else { return }
                self.capture.setFocusLocked(true)
            }
        }
    }

    @MainActor
    func stop() async {
        guard phase != .idle, phase != .stopping else { return }
        phase = .stopping
        accepting.set(false)
        capture.stop()
        motion.stop()
        UIApplication.shared.isIdleTimerDisabled = false

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            slamQueue.async {
                self.mapQueue.sync {}  // let an in-flight snapshot finish
                let bridge = self.bridge
                self.bridge = nil
                bridge?.shutdown()      // joins ORB-SLAM3's threads
                continuation.resume()
            }
        }
        phase = .idle
        keypoints = []
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    func resetMap() {
        slamQueue.async {
            self.bridge?.reset()
            self.upSamples = 0
            self.map.clear()
        }
    }

    /// Writes the map (PLY), keyframe trajectory (TUM) and session info into Documents/Exports.
    func exportFiles() async -> [URL] {
        await withCheckedContinuation { continuation in
            slamQueue.async {
                guard let bridge = self.bridge else {
                    continuation.resume(returning: [])
                    return
                }
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyyMMdd-HHmmss"
                let stamp = formatter.string(from: Date())
                let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                let folder = documents.appendingPathComponent("Exports/toast-\(stamp)", isDirectory: true)
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

                var urls: [URL] = []
                let ply = folder.appendingPathComponent("map.ply")
                if bridge.exportPointCloud(toPath: ply.path) { urls.append(ply) }
                let traj = folder.appendingPathComponent("keyframes_tum.txt")
                if bridge.exportTrajectory(toPath: traj.path) { urls.append(traj) }
                let info = folder.appendingPathComponent("session.json")
                if let data = self.sessionInfoJSON(), (try? data.write(to: info)) != nil { urls.append(info) }
                continuation.resume(returning: urls)
            }
        }
    }

    private func sessionInfoJSON() -> Data? {
        guard let config else { return nil }
        let info: [String: Any] = [
            "mode": activeMode.rawValue,
            "orbslam3_sensor": config.mode.rawValue,
            "image": ["width": config.width, "height": config.height, "fps": config.fps],
            "intrinsics": ["fx": config.fx, "fy": config.fy, "cx": config.cx, "cy": config.cy],
            "features": config.nFeatures,
            "camera": activeCameraDescription,
            "device": deviceDescription,
        ]
        return try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
    }

    // MARK: - Frames

    /// Capture data queue. Drops the frame if the tracker is still busy with the previous one.
    private func handle(_ frame: CapturedFrame) {
        guard accepting.get() else { return }
        let claimed = busy.mutate { isBusy -> Bool in
            if isBusy { return false }
            isBusy = true
            return true
        }
        guard claimed else {
            dropped.mutate { $0 += 1 }
            return
        }
        slamQueue.async {
            autoreleasepool { self.process(frame) }
            self.busy.set(false)
        }
    }

    /// SLAM queue.
    private func process(_ frame: CapturedFrame) {
        guard accepting.get() else { return }
        if bridge == nil {
            guard startSystem(with: frame) else { return }
        }
        guard let bridge else { return }

        // RGB-D modes need depth; skip the frame *before* draining the IMU so no motion is lost.
        if activeMode.usesLiDAR && frame.depth == nil { return }

        let after = lastFrameTime ?? (frame.timestamp - 0.1)
        let imu = activeMode.usesIMU
            ? motion.samples(after: after, until: frame.timestamp)
            : motion.samples(after: after, until: frame.timestamp, timeout: 0)

        let result: ORBTrackResult = imu.withUnsafeBufferPointer { buffer in
            let pointer = activeMode.usesIMU ? buffer.baseAddress : nil
            let count = activeMode.usesIMU ? buffer.count : 0
            if let depth = frame.depth, activeMode.usesLiDAR {
                return bridge.track(pixelBuffer: frame.pixelBuffer, depth: depth, timestamp: frame.timestamp, imu: pointer, imuCount: count)
            }
            return bridge.track(pixelBuffer: frame.pixelBuffer, timestamp: frame.timestamp, imu: pointer, imuCount: count)
        }

        if let last = lastFrameTime, frame.timestamp > last {
            let instantFPS = 1.0 / (frame.timestamp - last)
            fpsEMA = fpsEMA == 0 ? instantFPS : fpsEMA * 0.9 + instantFPS * 0.1
        }
        trackMsEMA = trackMsEMA == 0 ? result.trackMilliseconds : trackMsEMA * 0.9 + result.trackMilliseconds * 0.1
        lastFrameTime = frame.timestamp

        updatePoseAndUp(result)
        publishIfNeeded(result)
        requestSnapshotIfNeeded()
    }

    /// Builds the ORB-SLAM3 configuration from the first frame's intrinsics and starts the system.
    private func startSystem(with frame: CapturedFrame) -> Bool {
        guard let format = activeFormat else { return false }
        let bufferWidth = Float(CVPixelBufferGetWidth(frame.pixelBuffer))
        let bufferHeight = Float(CVPixelBufferGetHeight(frame.pixelBuffer))

        var fx: Float, fy: Float, cx: Float, cy: Float
        if let K = frame.intrinsics, K.columns.0.x > 0 {
            fx = K.columns.0.x
            fy = K.columns.1.y
            cx = K.columns.2.x
            cy = K.columns.2.y
            // The matrix may refer to the sensor's full resolution rather than this buffer.
            if abs(2 * cx / bufferWidth - 1) > 0.2 {
                let s = bufferWidth / (2 * cx)
                fx *= s; fy *= s; cx *= s; cy *= s
            }
        } else {
            // Fall back to the format's field of view.
            let hfov = format.horizontalFieldOfView * .pi / 180
            fx = (bufferWidth / 2) / tan(hfov / 2)
            fy = fx
            cx = bufferWidth / 2
            cy = bufferHeight / 2
        }

        // Processing size: the requested width, keeping the buffer's aspect ratio (4:3 normally).
        let target = settingsSnapshot.resolution
        let processWidth = min(target.width, Int(bufferWidth))
        let processHeight = Int((bufferHeight * Float(processWidth) / bufferWidth).rounded())
        let scale = Float(processWidth) / bufferWidth

        let config = ORBSessionConfig()
        config.mode = activeMode.bridgeMode
        config.fx = fx * scale
        config.fy = fy * scale
        config.cx = cx * scale
        config.cy = cy * scale
        config.width = Int32(processWidth)
        config.height = Int32(processHeight)
        config.fps = 30
        config.nFeatures = Int32(settingsSnapshot.features)
        config.loopClosing = settingsSnapshot.loopClosing
        config.cameraToBody = DeviceCalibration.T_bc
        let noise = DeviceCalibration.ImuNoise()
        config.noiseGyro = noise.noiseGyro
        config.noiseAcc = noise.noiseAcc
        config.gyroWalk = noise.gyroWalk
        config.accWalk = noise.accWalk
        config.imuFrequency = Float(DeviceCalibration.imuRate)

        let workDir = FileManager.default.temporaryDirectory.path
        do {
            bridge = try ORBSlamBridge(config: config, workDirectory: workDir)
            self.config = config
            DispatchQueue.main.async {
                self.processingSize = CGSize(width: processWidth, height: processHeight)
                self.phase = .running
            }
            return true
        } catch {
            accepting.set(false)
            DispatchQueue.main.async {
                self.phase = .failed(error.localizedDescription)
                self.capture.stop()
                self.motion.stop()
            }
            return false
        }
    }

    // MARK: - Publishing

    private func updatePoseAndUp(_ result: ORBTrackResult) {
        guard result.hasPose else {
            map.setPose(nil, up: upEstimate)
            return
        }
        let Twc = result.cameraToWorld
        if let motion = motion.latest {
            let gCam = DeviceCalibration.gravityInCamera(motion)
            let R = simd_float3x3(SIMD3(Twc.columns.0.x, Twc.columns.0.y, Twc.columns.0.z),
                                  SIMD3(Twc.columns.1.x, Twc.columns.1.y, Twc.columns.1.z),
                                  SIMD3(Twc.columns.2.x, Twc.columns.2.y, Twc.columns.2.z))
            let upWorld = -(R * gCam)
            let alpha: Float = upSamples < 10 ? 0.5 : 0.03
            upEstimate = simd_normalize(simd_mix(upEstimate, upWorld, SIMD3(repeating: alpha)))
            upSamples += 1
        }
        map.setPose(Twc, up: upEstimate)
    }

    private func publishIfNeeded(_ result: ORBTrackResult) {
        let now = CACurrentMediaTime()
        guard now - lastPublish > 1.0 / 15.0 else { return }
        lastPublish = now

        var kps: [ORBKeypoint] = []
        if wantsKeypoints.get(), let bridge {
            let data = bridge.trackedKeypoints()
            kps = data.withUnsafeBytes { Array($0.bindMemory(to: ORBKeypoint.self)) }
        }
        let status = TrackingStatus(
            state: result.state,
            fps: fpsEMA,
            trackMilliseconds: trackMsEMA,
            keypoints: Int(result.numKeypoints),
            trackedPoints: Int(result.numTrackedMapPoints),
            droppedFrames: dropped.get(),
            imuInitialized: lastImuInitialized
        )
        DispatchQueue.main.async {
            guard self.phase == .running else { return }
            self.status = status
            self.keypoints = kps
        }
    }

    private func requestSnapshotIfNeeded() {
        let now = CACurrentMediaTime()
        guard now - lastSnapshotRequest > 0.35, let bridge else { return }
        let claimed = snapshotInFlight.mutate { inFlight -> Bool in
            if inFlight { return false }
            inFlight = true
            return true
        }
        guard claimed else { return }
        lastSnapshotRequest = now

        mapQueue.async {
            let snapshot = bridge.snapshot(maxPoints: 120_000)
            let points: [Float] = snapshot.points.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            let keyframes: [simd_float4x4] = snapshot.keyframes.withUnsafeBytes { raw in
                Array(raw.bindMemory(to: simd_float4x4.self))
            }
            self.map.setMap(points: points, keyframes: keyframes)
            self.snapshotInFlight.set(false)

            self.slamQueue.async { self.absorb(snapshot) }
        }
    }

    /// SLAM queue: notices new maps, loop closures, merges and IMU initialisation.
    private func absorb(_ snapshot: ORBMapSnapshot) {
        let realigned = snapshot.mapId != lastMapId
            || snapshot.bigChangeIndex != lastBigChange
            || snapshot.imuInitialized != lastImuInitialized
        if realigned {
            upSamples = 0  // the world frame may have moved; re-estimate "up" quickly
        }
        lastMapId = snapshot.mapId
        lastBigChange = snapshot.bigChangeIndex
        lastImuInitialized = snapshot.imuInitialized

        let stats = MapStats(
            mapId: snapshot.mapId,
            maps: snapshot.numMaps,
            keyFrames: snapshot.numKeyFrames,
            mapPoints: snapshot.numMapPoints,
            loopClosures: snapshot.numLoopClosures,
            mapMerges: snapshot.numMapMerges
        )
        DispatchQueue.main.async {
            guard self.phase == .running else { return }
            self.stats = stats
        }
    }
}

// Thread safety is handled manually: mutable state is confined to `slamQueue` (or guarded by
// `Locked`), and published properties are only written on the main queue.
extension SLAMEngine: @unchecked Sendable {}
