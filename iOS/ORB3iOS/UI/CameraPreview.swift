import AVFoundation
import SwiftUI

/// Live camera preview with ORB keypoints drawn on top: mint dots are features matched to the
/// map, pink rings are new/unmatched features.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var keypoints: [ORBKeypoint]
    /// Size of the image ORB-SLAM3 processed (keypoint coordinates are in these pixels).
    var imageSize: CGSize
    var showKeypoints: Bool

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        if view.previewLayer.session !== session {
            view.previewLayer.session = session
        }
        view.update(keypoints: showKeypoints ? keypoints : [], imageSize: imageSize)
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    private let trackedLayer = CAShapeLayer()
    private let candidateLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        trackedLayer.fillColor = UIColor(red: 0.66, green: 0.90, blue: 0.81, alpha: 0.95).cgColor
        trackedLayer.strokeColor = UIColor(red: 0.36, green: 0.23, blue: 0.16, alpha: 0.6).cgColor
        trackedLayer.lineWidth = 0.75
        candidateLayer.fillColor = UIColor.clear.cgColor
        candidateLayer.strokeColor = UIColor(red: 1.0, green: 0.44, blue: 0.64, alpha: 0.85).cgColor
        candidateLayer.lineWidth = 1.2
        for l in [candidateLayer, trackedLayer] {
            l.actions = ["path": NSNull()]   // no implicit animation between frames
            layer.addSublayer(l)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        trackedLayer.frame = bounds
        candidateLayer.frame = bounds
    }

    func update(keypoints: [ORBKeypoint], imageSize: CGSize) {
        guard imageSize.width > 0, imageSize.height > 0 else { return }
        let tracked = CGMutablePath()
        let candidates = CGMutablePath()
        let w = imageSize.width, h = imageSize.height
        for kp in keypoints {
            // Keypoints are in the sensor's native landscape frame, i.e. "capture device" space.
            let devicePoint = CGPoint(x: CGFloat(kp.x) / w, y: CGFloat(kp.y) / h)
            let p = previewLayer.layerPointConverted(fromCaptureDevicePoint: devicePoint)
            if kp.tracked != 0 {
                tracked.addRoundedRect(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6), cornerWidth: 1.5, cornerHeight: 1.5)
            } else {
                candidates.addEllipse(in: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5))
            }
        }
        trackedLayer.path = tracked
        candidateLayer.path = candidates
    }
}
