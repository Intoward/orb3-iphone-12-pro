import AVFoundation
import CoreMedia
import simd

/// One camera frame ready for SLAM.
struct CapturedFrame {
    let pixelBuffer: CVPixelBuffer          // 420f, native landscape orientation
    let depth: CVPixelBuffer?               // DepthFloat32 in metres, registered to the image
    let timestamp: Double                   // host clock seconds (same clock as CoreMotion)
    let intrinsics: simd_float3x3?          // pixels of `pixelBuffer`, if the camera provided them
}

enum CaptureError: LocalizedError {
    case permissionDenied
    case noCamera
    case noLiDAR
    case configurationFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied: return "Camera access is off. Enable it in Settings › ORB3 Toast."
        case .noCamera: return "No rear camera is available."
        case .noLiDAR: return "This device has no LiDAR depth camera."
        case .configurationFailed(let why): return "Could not configure the camera: \(why)"
        }
    }
}

/// Owns the AVCaptureSession. Frames are delivered on a private serial queue via `onFrame`.
///
/// SLAM-specific tuning for the iPhone 12 Pro rear wide camera:
/// * 4:3 full-field-of-view format near 640x480, 420f (the luma plane goes straight to ORB-SLAM3)
/// * fixed frame rate, video stabilisation off (it warps the geometry), HDR off
/// * exposure time capped to limit motion blur, focus locked while mapping (focus breathing
///   changes the focal length)
/// * per-frame intrinsic matrix delivery, timestamps converted to the host clock
final class CaptureManager: NSObject {
    struct Configuration: Equatable {
        var useLiDAR = false
        var width = 640
        var height = 480
        var fps = 30
        var maxExposureSeconds = 1.0 / 120.0
    }

    struct ActiveFormat {
        let width: Int
        let height: Int
        let horizontalFieldOfView: Float   // degrees
        let depthWidth: Int?
        let depthHeight: Int?
        let deviceName: String
    }

    let session = AVCaptureSession()
    /// Called on the capture data queue.
    var onFrame: ((CapturedFrame) -> Void)?

    private let sessionQueue = DispatchQueue(label: "toast.capture.session")
    private let dataQueue = DispatchQueue(label: "toast.capture.data", qos: .userInteractive)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let depthOutput = AVCaptureDepthDataOutput()
    private var synchronizer: AVCaptureDataOutputSynchronizer?
    private var device: AVCaptureDevice?
    private var captureClock: CMClock = CMClockGetHostTimeClock()

    static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    // MARK: Configuration

    func configure(_ config: Configuration) async throws -> ActiveFormat {
        try await withCheckedThrowingContinuation { continuation in
            sessionQueue.async {
                do {
                    continuation.resume(returning: try self.configureOnQueue(config))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func configureOnQueue(_ config: Configuration) throws -> ActiveFormat {
        let deviceType: AVCaptureDevice.DeviceType = config.useLiDAR ? .builtInLiDARDepthCamera : .builtInWideAngleCamera
        guard let device = AVCaptureDevice.default(deviceType, for: .video, position: .back) else {
            throw config.useLiDAR ? CaptureError.noLiDAR : CaptureError.noCamera
        }
        guard let format = Self.bestFormat(for: device, config: config) else {
            throw CaptureError.configurationFailed("no suitable \(config.width)x\(config.height) format")
        }
        let depthFormat = config.useLiDAR ? Self.bestDepthFormat(for: format) : nil
        if config.useLiDAR && depthFormat == nil {
            throw CaptureError.configurationFailed("the LiDAR format has no float depth")
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }
        synchronizer = nil

        session.sessionPreset = .inputPriority
        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            throw CaptureError.configurationFailed(error.localizedDescription)
        }
        guard session.canAddInput(input) else { throw CaptureError.configurationFailed("cannot add camera input") }
        session.addInput(input)

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        guard session.canAddOutput(videoOutput) else { throw CaptureError.configurationFailed("cannot add video output") }
        session.addOutput(videoOutput)

        if config.useLiDAR {
            guard session.canAddOutput(depthOutput) else { throw CaptureError.configurationFailed("cannot add depth output") }
            session.addOutput(depthOutput)
            depthOutput.isFilteringEnabled = false     // no temporal smoothing: it lags during motion
            depthOutput.alwaysDiscardsLateDepthData = true
        }

        if let connection = videoOutput.connection(with: .video) {
            if connection.isCameraIntrinsicMatrixDeliverySupported {
                connection.isCameraIntrinsicMatrixDeliveryEnabled = true
            }
            if connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .off
            }
        }

        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }

            device.activeFormat = format
            if let depthFormat { device.activeDepthDataFormat = depthFormat }

            let frameDuration = CMTime(value: 1, timescale: CMTimeScale(config.fps))
            device.activeVideoMinFrameDuration = frameDuration
            device.activeVideoMaxFrameDuration = frameDuration
            if let depthFormat,
               depthFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= Double(config.fps) && Double(config.fps) <= $0.maxFrameRate }) {
                // Out-of-range values raise an Objective-C exception, hence the check.
                device.activeDepthDataMinFrameDuration = frameDuration
            }

            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isSmoothAutoFocusSupported {
                device.isSmoothAutoFocusEnabled = false
            }
            device.isSubjectAreaChangeMonitoringEnabled = false

            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
                let wanted = CMTime(seconds: config.maxExposureSeconds, preferredTimescale: 1_000_000)
                let lower = format.minExposureDuration
                let upper = format.maxExposureDuration
                device.activeMaxExposureDuration = CMTimeMaximum(lower, CMTimeMinimum(upper, wanted))
            }
            if format.isVideoHDRSupported {
                device.automaticallyAdjustsVideoHDREnabled = false
                device.isVideoHDREnabled = false
            }
            if device.isLowLightBoostSupported {
                device.automaticallyEnablesLowLightBoostWhenAvailable = false
            }
        } catch {
            throw CaptureError.configurationFailed(error.localizedDescription)
        }

        if config.useLiDAR {
            let sync = AVCaptureDataOutputSynchronizer(dataOutputs: [videoOutput, depthOutput])
            sync.setDelegate(self, queue: dataQueue)
            synchronizer = sync
            videoOutput.setSampleBufferDelegate(nil, queue: nil)
        } else {
            videoOutput.setSampleBufferDelegate(self, queue: dataQueue)
        }

        self.device = device
        captureClock = session.synchronizationClock ?? CMClockGetHostTimeClock()

        let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let depthDims = depthFormat.map { CMVideoFormatDescriptionGetDimensions($0.formatDescription) }
        return ActiveFormat(
            width: Int(dims.width),
            height: Int(dims.height),
            horizontalFieldOfView: format.videoFieldOfView,
            depthWidth: depthDims.map { Int($0.width) },
            depthHeight: depthDims.map { Int($0.height) },
            deviceName: device.localizedName
        )
    }

    /// Smallest 4:3 420f format that is at least the requested size, supports the frame rate (and
    /// depth when needed), preferring the widest field of view and binned (lower-noise) modes.
    private static func bestFormat(for device: AVCaptureDevice, config: Configuration) -> AVCaptureDevice.Format? {
        func dims(_ f: AVCaptureDevice.Format) -> CMVideoDimensions { CMVideoFormatDescriptionGetDimensions(f.formatDescription) }
        let fps = Double(config.fps)
        let usable = device.formats.filter { f in
            let d = dims(f)
            return CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                && Int(d.width) >= config.width && Int(d.height) >= config.height
                && f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= fps && fps <= $0.maxFrameRate }
                && (!config.useLiDAR || !f.supportedDepthDataFormats.isEmpty)
        }
        let fourByThree = usable.filter { Int(dims($0).width) * 3 == Int(dims($0).height) * 4 }
        let pool = fourByThree.isEmpty ? usable : fourByThree
        return pool.min { a, b in
            let da = dims(a), db = dims(b)
            if da.width != db.width { return da.width < db.width }
            if a.videoFieldOfView != b.videoFieldOfView { return a.videoFieldOfView > b.videoFieldOfView }
            return a.isVideoBinned && !b.isVideoBinned
        }
    }

    private static func bestDepthFormat(for format: AVCaptureDevice.Format) -> AVCaptureDevice.Format? {
        let floats = format.supportedDepthDataFormats.filter {
            let type = CMFormatDescriptionGetMediaSubType($0.formatDescription)
            return type == kCVPixelFormatType_DepthFloat32 || type == kCVPixelFormatType_DepthFloat16
        }
        return floats.max { a, b in
            CMVideoFormatDescriptionGetDimensions(a.formatDescription).width < CMVideoFormatDescriptionGetDimensions(b.formatDescription).width
        }
    }

    // MARK: Control

    func start() {
        sessionQueue.async {
            if !self.session.isRunning { self.session.startRunning() }
            self.captureClock = self.session.synchronizationClock ?? CMClockGetHostTimeClock()
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    /// Locks focus at the current lens position so the focal length stays constant while mapping.
    func setFocusLocked(_ locked: Bool) {
        sessionQueue.async {
            guard let device = self.device, (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }
            if locked, device.isFocusModeSupported(.locked) {
                device.focusMode = .locked
            } else if !locked, device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
        }
    }

    // MARK: Frame delivery

    private func deliver(_ sampleBuffer: CMSampleBuffer, depth: CVPixelBuffer?) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let hostTime = CMSyncConvertTime(pts, from: captureClock, to: CMClockGetHostTimeClock())
        var intrinsics: simd_float3x3?
        if let data = CMGetAttachment(sampleBuffer, key: kCMSampleBufferAttachmentKey_CameraIntrinsicMatrix,
                                      attachmentModeOut: nil) as? Data,
           data.count >= MemoryLayout<simd_float3x3>.size {
            intrinsics = data.withUnsafeBytes { $0.loadUnaligned(as: simd_float3x3.self) }
        }
        onFrame?(CapturedFrame(pixelBuffer: pixelBuffer, depth: depth, timestamp: CMTimeGetSeconds(hostTime),
                               intrinsics: intrinsics))
    }
}

extension CaptureManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        deliver(sampleBuffer, depth: nil)
    }
}

extension CaptureManager: AVCaptureDataOutputSynchronizerDelegate {
    func dataOutputSynchronizer(_ synchronizer: AVCaptureDataOutputSynchronizer,
                                didOutput synchronizedDataCollection: AVCaptureSynchronizedDataCollection) {
        guard let video = synchronizedDataCollection.synchronizedData(for: videoOutput) as? AVCaptureSynchronizedSampleBufferData,
              !video.sampleBufferWasDropped else { return }
        var depthMap: CVPixelBuffer?
        if let synced = synchronizedDataCollection.synchronizedData(for: depthOutput) as? AVCaptureSynchronizedDepthData,
           !synced.depthDataWasDropped {
            var depthData = synced.depthData
            if depthData.depthDataType != kCVPixelFormatType_DepthFloat32 {
                depthData = depthData.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)
            }
            depthMap = depthData.depthDataMap
        }
        deliver(video.sampleBuffer, depth: depthMap)
    }
}

// Session work runs on `sessionQueue`, frame delivery on `dataQueue`.
extension CaptureManager: @unchecked Sendable {}
