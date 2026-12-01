// SlamSession — a small, platform-independent C++ facade over ORB_SLAM3::System.
//
// The iOS app talks to this class through the Objective-C++ bridge (ORBSlamBridge.mm), and the
// macOS host test (Tools/HostTest) drives exactly the same code with public datasets. Nothing in
// here depends on Apple frameworks.
//
// Copyright (C) 2026 ORB3 iPhone contributors. Licensed under the GNU GPL v3 (see LICENSE).

#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include <opencv2/core/mat.hpp>

namespace ORB_SLAM3 { class System; }

namespace toast {

enum class SensorMode : int {
    Monocular = 0,          // camera only (arbitrary scale)
    MonocularInertial = 1,  // camera + IMU (metric scale once the IMU is initialised)
    RGBD = 2,               // camera + LiDAR depth (metric)
    RGBDInertial = 3,       // camera + LiDAR depth + IMU
};

inline bool usesIMU(SensorMode m) { return m == SensorMode::MonocularInertial || m == SensorMode::RGBDInertial; }
inline bool usesDepth(SensorMode m) { return m == SensorMode::RGBD || m == SensorMode::RGBDInertial; }

struct CameraIntrinsics {
    float fx = 0, fy = 0, cx = 0, cy = 0;
    float k1 = 0, k2 = 0, p1 = 0, p2 = 0;  // radial-tangential distortion (0 = none)
    int width = 0, height = 0;
    int fps = 30;
};

struct ImuNoise {
    // Continuous-time noise densities / random walks, as in the ORB-SLAM3 settings files.
    float noiseGyro = 2.0e-3f;   // rad/s/sqrt(Hz)
    float noiseAcc  = 2.0e-2f;   // m/s^2/sqrt(Hz)
    float gyroWalk  = 2.0e-5f;   // rad/s^2/sqrt(Hz)
    float accWalk   = 2.0e-3f;   // m/s^3/sqrt(Hz)
    float frequency = 100.0f;    // Hz
};

struct SessionConfig {
    SensorMode mode = SensorMode::Monocular;
    CameraIntrinsics camera;

    // ORB extractor
    int nFeatures = 1000;
    float scaleFactor = 1.2f;
    int nLevels = 8;
    int iniThFAST = 20;
    int minThFAST = 7;

    // IMU
    ImuNoise imu;
    // Camera -> body (IMU) transform, row-major 4x4. Identity by default.
    float Tbc[16] = {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1};
    bool insertKFsWhenLost = true;

    // RGB-D: ORB-SLAM3 treats depth as a virtual stereo rig with baseline `depthBaseline`; points
    // closer than depthBaseline * thDepth metres are trusted from a single frame.
    float depthBaseline = 0.08f;
    float thDepth = 50.0f;
    float depthMapFactor = 1.0f;  // depth values are metres already

    float thFarPoints = 0.0f;     // 0 = keep all points
    bool loopClosing = true;
};

struct ImuSample {
    double t;           // seconds, same clock as the image timestamps
    float ax, ay, az;   // specific force in m/s^2, body frame
    float gx, gy, gz;   // angular velocity in rad/s, body frame
};

// Mirrors ORB_SLAM3::Tracking::eTrackingState.
enum class TrackingState : int {
    SystemNotReady = -1,
    NoImagesYet = 0,
    NotInitialized = 1,
    Ok = 2,
    RecentlyLost = 3,
    Lost = 4,
    OkKLT = 5,
};

struct TrackResult {
    int state = (int)TrackingState::NoImagesYet;
    bool hasPose = false;
    float Twc[16] = {0};          // camera -> world, column-major (simd/Metal friendly)
    int numKeypoints = 0;
    int numTrackedMapPoints = 0;
    double trackMs = 0;
};

struct Keypoint {
    float x, y;       // pixels in the input image
    uint8_t tracked;  // 1 if matched to a map point in this frame
};

struct MapSnapshot {
    std::vector<float> points;     // xyz triplets, world frame
    std::vector<float> keyframes;  // 16 floats per keyframe: Twc column-major, sorted by id
    int numMaps = 0;
    int mapId = -1;
    int numKeyFrames = 0;
    int numMapPoints = 0;
    bool imuInitialized = false;
    int bigChangeIndex = 0;        // increments on loop closure / global BA / map merge
    int loopClosures = 0;          // loops corrected since the session started
    int mapMerges = 0;             // maps merged since the session started
};

class SlamSession {
public:
    // Loads (once per process) the ORB vocabulary. *.bin uses the fast binary loader, anything
    // else is parsed as ORBvoc.txt. Thread-safe; returns false and fills `error` on failure.
    static bool loadVocabulary(const std::string& path, std::string& error);
    static bool isVocabularyLoaded();

    // Builds the ORB-SLAM3 YAML settings for `config` (exposed for testing).
    static std::string buildSettingsYAML(const SessionConfig& config);

    // Creates the SLAM system. Writes the generated settings into `workDir`. Throws
    // std::runtime_error on failure (e.g. vocabulary not loaded, invalid configuration).
    SlamSession(const SessionConfig& config, const std::string& workDir);
    // Stops ORB-SLAM3's threads and frees the map. May block for a moment while a running
    // optimisation is aborted, so call it off the main thread.
    ~SlamSession();

    SlamSession(const SlamSession&) = delete;
    SlamSession& operator=(const SlamSession&) = delete;

    const SessionConfig& config() const { return config_; }

    // Track one 8-bit grayscale image (the luma plane of a camera buffer can be passed directly;
    // it is copied internally). `imu` holds the measurements since the previous frame. Images
    // larger than config.camera.width x height are downscaled to that size first.
    TrackResult trackMonocular(const uint8_t* gray, int width, int height, size_t bytesPerRow,
                               double timestamp, const ImuSample* imu, size_t imuCount);

    // Same, plus a float32 depth map in metres. The depth map may have a lower resolution than the
    // image (e.g. 320x240 LiDAR depth for a 640x480 image); it is resized with nearest-neighbour.
    TrackResult trackRGBD(const uint8_t* gray, int width, int height, size_t bytesPerRow,
                          const float* depth, int depthWidth, int depthHeight, size_t depthBytesPerRow,
                          double timestamp, const ImuSample* imu, size_t imuCount);

    // Keypoints of the most recently tracked frame.
    std::vector<Keypoint> trackedKeypoints();

    // Copies the active map. At most `maxPoints` points are returned (uniformly subsampled).
    void snapshot(MapSnapshot& out, size_t maxPoints);

    // Discards the current map(s) and starts over (applied before the next tracked frame).
    void reset();

    // Exports. Return false on I/O error.
    bool exportPointCloudPLY(const std::string& path);
    bool exportKeyFrameTrajectoryTUM(const std::string& path);

private:
    TrackResult finishTrack(double startTime);
    cv::Mat prepareImage(const uint8_t* gray, int width, int height, size_t bytesPerRow);

    cv::Mat scaled_;
    SessionConfig config_;
    std::unique_ptr<ORB_SLAM3::System> system_;
    std::mutex trackMutex_;
};

} // namespace toast
