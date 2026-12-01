import AVFoundation
import CoreMotion
import simd

/// Sensor geometry and noise figures for the iPhone 12 Pro's rear wide camera and IMU.
///
/// Frames
/// ------
/// * Body frame `b` = CoreMotion device frame: +x to the right of the screen, +y towards the top
///   of the phone, +z out of the screen (all in portrait).
/// * Camera frame `c` = OpenCV/ORB-SLAM3 convention for the *native* (landscape) sensor buffer:
///   +x along image columns, +y down image rows, +z out of the back lens into the scene.
///
/// The rear camera's native buffer is "landscape right": image +x points towards the bottom
/// (home-indicator end) of the phone and image +y towards the phone's left edge, so
///   x_c = -y_b,  y_c = -x_b,  z_c = -z_b.
enum DeviceCalibration {
    /// Rotation taking camera-frame vectors into the body frame (columns = camera axes in `b`).
    static let R_bc = simd_float3x3(columns: (
        SIMD3<Float>(0, -1, 0),   // camera x
        SIMD3<Float>(-1, 0, 0),   // camera y
        SIMD3<Float>(0, 0, -1)    // camera z
    ))

    /// Lever arm from the IMU to the wide camera, metres in the body frame. Apple does not publish
    /// the IMU location; a few centimetres of error has little effect on ORB-SLAM3 in practice.
    static let t_bc = SIMD3<Float>(0, 0, 0)

    /// T_b_c (camera -> body), as ORB-SLAM3's `IMU.T_b_c1`.
    static var T_bc: simd_float4x4 {
        var T = matrix_identity_float4x4
        T.columns.0 = SIMD4<Float>(R_bc.columns.0, 0)
        T.columns.1 = SIMD4<Float>(R_bc.columns.1, 0)
        T.columns.2 = SIMD4<Float>(R_bc.columns.2, 0)
        T.columns.3 = SIMD4<Float>(t_bc, 1)
        return T
    }

    /// Continuous-time IMU noise model. Phone MEMS IMUs are noisier than the ADIS16448 used in
    /// EuRoC, and handheld use adds vibration, so the datasheet figures are inflated ~5–10x.
    struct ImuNoise: Codable, Equatable {
        var noiseGyro: Float = 2.0e-3   // rad/s/√Hz
        var noiseAcc: Float = 2.0e-2    // m/s²/√Hz
        var gyroWalk: Float = 2.0e-5    // rad/s²/√Hz
        var accWalk: Float = 2.0e-3     // m/s³/√Hz
    }

    /// CoreMotion's device-motion rate. iPhones deliver fused device motion at up to 100 Hz.
    static let imuRate: Double = 100

    static let gravity: Float = 9.81

    /// Converts CoreMotion device motion into an ORB-SLAM3 IMU sample (body frame).
    /// CoreMotion reports acceleration in g with the opposite sign of an accelerometer's specific
    /// force (a phone lying face-up reads z = -1 g), hence the negation.
    @inline(__always)
    static func imuSample(from motion: CMDeviceMotion) -> ORBImuSample {
        let a = motion.gravity
        let u = motion.userAcceleration
        let r = motion.rotationRate
        return ORBImuSample(
            t: motion.timestamp,
            ax: Float(-(a.x + u.x)) * gravity,
            ay: Float(-(a.y + u.y)) * gravity,
            az: Float(-(a.z + u.z)) * gravity,
            gx: Float(r.x), gy: Float(r.y), gz: Float(r.z)
        )
    }

    /// Unit gravity direction ("down") in the camera frame.
    static func gravityInCamera(_ motion: CMDeviceMotion) -> SIMD3<Float> {
        let g_b = SIMD3<Float>(Float(motion.gravity.x), Float(motion.gravity.y), Float(motion.gravity.z))
        return simd_normalize(R_bc.transpose * g_b)
    }

    /// Whether the rear LiDAR depth camera is available (iPhone 12 Pro / Pro Max and later Pros).
    static var hasLiDAR: Bool {
        AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back) != nil
    }
}
