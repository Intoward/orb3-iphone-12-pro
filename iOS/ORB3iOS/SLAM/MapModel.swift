import Foundation
import simd

/// A value protected by a lock, for state shared between the capture, SLAM and main queues.
final class Locked<Value> {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func get() -> Value { lock.withLock { value } }
    func set(_ newValue: Value) { lock.withLock { value = newValue } }
    @discardableResult
    func mutate<R>(_ body: (inout Value) -> R) -> R { lock.withLock { body(&value) } }
}

/// Latest map data for the Metal renderer. Written from the SLAM/map queues, read on the render
/// thread; `version` lets the renderer skip re-uploading unchanged data.
final class MapModel {
    struct Contents {
        var points: [Float] = []            // packed xyz (matches Metal's packed_float3)
        var keyframes: [simd_float4x4] = []
        var cameraPose: simd_float4x4?
        var up = SIMD3<Float>(0, -1, 0)
        var mapVersion = 0
        var poseVersion = 0
    }

    private let storage = Locked(Contents())

    func read() -> Contents { storage.get() }

    func setMap(points: [Float], keyframes: [simd_float4x4]) {
        storage.mutate {
            $0.points = points
            $0.keyframes = keyframes
            $0.mapVersion &+= 1
        }
    }

    func setPose(_ pose: simd_float4x4?, up: SIMD3<Float>) {
        storage.mutate {
            $0.cameraPose = pose
            $0.up = up
            $0.poseVersion &+= 1
        }
    }

    func clear() { storage.set(Contents()) }
}
