import CoreMotion
import Foundation


/// Streams CoreMotion device motion into a time-ordered buffer that the SLAM thread drains
/// frame by frame. Timestamps use the host clock (seconds since boot), the same clock the camera
/// frames are converted to.
final class MotionManager {
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "toast.motion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()

    private let lock = NSLock()
    private var samples: [ORBImuSample] = []
    private var latestMotion: CMDeviceMotion?
    private let condition = NSCondition()

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        lock.withLock { samples.removeAll(keepingCapacity: true) }
        manager.deviceMotionUpdateInterval = 1.0 / DeviceCalibration.imuRate
        // xArbitraryZVertical: gyro + accelerometer fusion only (no magnetometer).
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let sample = DeviceCalibration.imuSample(from: motion)
            self.lock.withLock {
                if let last = self.samples.last, sample.t <= last.t { return }
                self.samples.append(sample)
                if self.samples.count > 4000 { self.samples.removeFirst(self.samples.count - 2000) }
                self.latestMotion = motion
            }
            self.condition.lock()
            self.condition.broadcast()
            self.condition.unlock()
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        lock.withLock {
            samples.removeAll()
            latestMotion = nil
        }
    }

    /// Latest fused device motion (used for the gravity direction of the map view).
    var latest: CMDeviceMotion? { lock.withLock { latestMotion } }

    /// Returns the samples with `after < t <= until`, waiting up to `timeout` for the IMU to catch
    /// up with the frame (device-motion callbacks can lag the camera by a few milliseconds).
    /// Samples at or before `until` are removed from the buffer.
    func samples(after: Double, until: Double, timeout: TimeInterval = 0.03) -> [ORBImuSample] {
        let deadline = Date(timeIntervalSinceNow: timeout)
        condition.lock()
        while (lock.withLock { samples.last?.t ?? -.infinity }) < until {
            if !condition.wait(until: deadline) { break }
        }
        condition.unlock()

        return lock.withLock {
            guard let end = samples.lastIndex(where: { $0.t <= until }) else { return [] }
            let slice = samples[...end].filter { $0.t > after }
            samples.removeSubrange(...end)
            return slice
        }
    }
}
