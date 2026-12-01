import Combine
import Foundation

/// The four ORB-SLAM3 sensor configurations the iPhone 12 Pro can feed.
enum SLAMMode: String, CaseIterable, Identifiable, Codable {
    case mono
    case monoInertial
    case lidar
    case lidarInertial

    var id: String { rawValue }

    var bridgeMode: ORBSensorMode {
        switch self {
        case .mono: return .monocular
        case .monoInertial: return .monocularInertial
        case .lidar: return .rgbd
        case .lidarInertial: return .rgbdInertial
        }
    }

    var usesIMU: Bool { self == .monoInertial || self == .lidarInertial }
    var usesLiDAR: Bool { self == .lidar || self == .lidarInertial }

    var title: String {
        switch self {
        case .mono: return "Mono"
        case .monoInertial: return "Mono + IMU"
        case .lidar: return "LiDAR"
        case .lidarInertial: return "LiDAR + IMU"
        }
    }

    var japanese: String {
        switch self {
        case .mono: return "たんがん"
        case .monoInertial: return "かんせい"
        case .lidar: return "しんど"
        case .lidarInertial: return "ぜんぶ"
        }
    }

    var symbol: String {
        switch self {
        case .mono: return "camera"
        case .monoInertial: return "gyroscope"
        case .lidar: return "dot.radiowaves.left.and.right"
        case .lidarInertial: return "sparkles"
        }
    }

    var blurb: String {
        switch self {
        case .mono: return "Camera only. Up-to-scale map, needs a sideways wiggle to start."
        case .monoInertial: return "Camera + gyro/accel. Metric scale after a few seconds of motion."
        case .lidar: return "Camera + LiDAR depth. Instant start, metric scale. Most robust."
        case .lidarInertial: return "Camera + LiDAR + IMU. Metric, best through fast motion."
        }
    }

    /// What to tell the user while ORB-SLAM3 is initialising.
    var initHint: String {
        switch self {
        case .mono: return "Slide the phone sideways slowly ~20 cm ✦"
        case .monoInertial: return "Slide sideways, then wave gently in a figure-8 ✦"
        case .lidar, .lidarInertial: return "Point at a textured scene within ~4 m ✦"
        }
    }
}

enum ProcessingResolution: String, CaseIterable, Identifiable, Codable {
    case vga = "640x480"
    case large = "960x720"

    var id: String { rawValue }
    var width: Int { self == .vga ? 640 : 960 }
    var height: Int { self == .vga ? 480 : 720 }
    var label: String { self == .vga ? "640×480 · fast" : "960×720 · detailed" }
}

/// User preferences, persisted in UserDefaults.
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var mode: SLAMMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    @Published var resolution: ProcessingResolution { didSet { defaults.set(resolution.rawValue, forKey: "resolution") } }
    @Published var features: Int { didSet { defaults.set(features, forKey: "features") } }
    @Published var showKeypoints: Bool { didSet { defaults.set(showKeypoints, forKey: "showKeypoints") } }
    @Published var lockFocus: Bool { didSet { defaults.set(lockFocus, forKey: "lockFocus") } }
    @Published var loopClosing: Bool { didSet { defaults.set(loopClosing, forKey: "loopClosing") } }
    /// Longest allowed exposure, as the denominator of 1/x s.
    @Published var shutterLimit: Int { didSet { defaults.set(shutterLimit, forKey: "shutterLimit") } }

    static let featureRange = 500...2000
    static let shutterOptions = [60, 120, 250]

    init() {
        let hasLiDAR = DeviceCalibration.hasLiDAR
        let storedMode = defaults.string(forKey: "mode").flatMap(SLAMMode.init(rawValue:))
        mode = storedMode.flatMap { !$0.usesLiDAR || hasLiDAR ? $0 : nil } ?? (hasLiDAR ? .lidar : .mono)
        resolution = defaults.string(forKey: "resolution").flatMap(ProcessingResolution.init(rawValue:)) ?? .vga
        let storedFeatures = defaults.integer(forKey: "features")
        features = AppSettings.featureRange.contains(storedFeatures) ? storedFeatures : 1000
        showKeypoints = defaults.object(forKey: "showKeypoints") as? Bool ?? true
        lockFocus = defaults.object(forKey: "lockFocus") as? Bool ?? true
        loopClosing = defaults.object(forKey: "loopClosing") as? Bool ?? true
        let storedShutter = defaults.integer(forKey: "shutterLimit")
        shutterLimit = AppSettings.shutterOptions.contains(storedShutter) ? storedShutter : 120
    }

    func restoreDefaults() {
        resolution = .vga
        features = 1000
        showKeypoints = true
        lockFocus = true
        loopClosing = true
        shutterLimit = 120
    }
}
