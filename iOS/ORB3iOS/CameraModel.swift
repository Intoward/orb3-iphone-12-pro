import AVFoundation
import Combine
import Foundation

final class CameraModel: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published private(set) var status = "Waiting for camera permission"

    let session = AVCaptureSession()
    var onFrame: ((CMSampleBuffer) -> Void)?

    private let sessionQueue = DispatchQueue(label: "com.intoward.orb3.camera")
    private let frameQueue = DispatchQueue(label: "com.intoward.orb3.frames")
    private var isConfigured = false

    func start() {
        Task {
            let authorized: Bool
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                authorized = true
            case .notDetermined:
                authorized = await AVCaptureDevice.requestAccess(for: .video)
            default:
                authorized = false
            }

            guard authorized else {
                status = "Camera permission is required. Enable it in Settings."
                return
            }

            status = "Starting camera…"
            sessionQueue.async { [weak self] in
                self?.configureAndStart()
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
            DispatchQueue.main.async {
                self.status = "Camera stopped"
            }
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        onFrame?(sampleBuffer)
    }

    private func configureAndStart() {
        do {
            if !isConfigured {
                guard let device = AVCaptureDevice.default(
                    .builtInWideAngleCamera,
                    for: .video,
                    position: .back
                ) else {
                    throw CameraError.noRearCamera
                }

                let input = try AVCaptureDeviceInput(device: device)
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
                ]
                output.setSampleBufferDelegate(self, queue: frameQueue)

                guard session.canAddInput(input), session.canAddOutput(output) else {
                    throw CameraError.cannotConfigureSession
                }

                session.beginConfiguration()
                session.sessionPreset = .high
                session.addInput(input)
                session.addOutput(output)
                session.commitConfiguration()
                isConfigured = true
            }

            session.startRunning()
            DispatchQueue.main.async { [weak self] in
                self?.status = "Camera active — waiting for SLAM engine"
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.status = "Camera error: \(error.localizedDescription)"
            }
        }
    }
}

private enum CameraError: LocalizedError {
    case noRearCamera
    case cannotConfigureSession

    var errorDescription: String? {
        switch self {
        case .noRearCamera:
            return "No rear camera is available."
        case .cannotConfigureSession:
            return "The camera capture session could not be configured."
        }
    }
}
