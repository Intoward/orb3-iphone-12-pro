// SlamSession — see SlamSession.hpp.
//
// Copyright (C) 2026 ORB3 iPhone contributors. Licensed under the GNU GPL v3 (see LICENSE).

#include "SlamSession.hpp"

#include "System.h"
#include "Atlas.h"
#include "Map.h"
#include "KeyFrame.h"
#include "MapPoint.h"
#include "ImuTypes.h"

#include <opencv2/core/core.hpp>
#include <opencv2/imgproc/imgproc.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <fstream>
#include <iomanip>
#include <locale>
#include <sstream>
#include <stdexcept>

namespace toast {

namespace {

std::mutex gVocabularyMutex;
ORB_SLAM3::ORBVocabulary* gVocabulary = nullptr;  // process lifetime, shared by all sessions

double nowMs() {
    using namespace std::chrono;
    return duration<double, std::milli>(steady_clock::now().time_since_epoch()).count();
}

ORB_SLAM3::System::eSensor toSensor(SensorMode mode) {
    switch (mode) {
        case SensorMode::Monocular: return ORB_SLAM3::System::MONOCULAR;
        case SensorMode::MonocularInertial: return ORB_SLAM3::System::IMU_MONOCULAR;
        case SensorMode::RGBD: return ORB_SLAM3::System::RGBD;
        case SensorMode::RGBDInertial: return ORB_SLAM3::System::IMU_RGBD;
    }
    return ORB_SLAM3::System::MONOCULAR;
}

// cv::FileStorage distinguishes reals from integers, so reals must always carry a decimal point.
std::string real(double v) {
    std::ostringstream os;
    os.imbue(std::locale::classic());
    os << std::setprecision(9) << v;
    std::string s = os.str();
    if (s.find_first_of(".eE") == std::string::npos && s.find("nan") == std::string::npos && s.find("inf") == std::string::npos)
        s += ".0";
    return s;
}

void writeColumnMajor(const Sophus::SE3f& T, float out[16]) {
    const Eigen::Matrix4f M = T.matrix();
    for (int c = 0; c < 4; ++c)
        for (int r = 0; r < 4; ++r)
            out[c * 4 + r] = M(r, c);
}

std::vector<ORB_SLAM3::IMU::Point> toImuPoints(const ImuSample* imu, size_t count) {
    std::vector<ORB_SLAM3::IMU::Point> points;
    points.reserve(count);
    for (size_t i = 0; i < count; ++i) {
        const ImuSample& s = imu[i];
        points.emplace_back(s.ax, s.ay, s.az, s.gx, s.gy, s.gz, s.t);
    }
    return points;
}

} // namespace

// MARK: - Vocabulary

bool SlamSession::loadVocabulary(const std::string& path, std::string& error) {
    std::lock_guard<std::mutex> lock(gVocabularyMutex);
    if (gVocabulary)
        return true;
    try {
        gVocabulary = ORB_SLAM3::System::LoadVocabulary(path);
        return true;
    } catch (const std::exception& e) {
        error = e.what();
        return false;
    }
}

bool SlamSession::isVocabularyLoaded() {
    std::lock_guard<std::mutex> lock(gVocabularyMutex);
    return gVocabulary != nullptr;
}

// MARK: - Settings

std::string SlamSession::buildSettingsYAML(const SessionConfig& c) {
    const CameraIntrinsics& k = c.camera;
    if (k.width <= 0 || k.height <= 0 || k.fx <= 0 || k.fy <= 0)
        throw std::invalid_argument("SlamSession: invalid camera intrinsics");

    std::ostringstream y;
    y.imbue(std::locale::classic());
    y << "%YAML:1.0\n";
    y << "File.version: \"1.0\"\n";
    y << "Camera.type: \"PinHole\"\n";
    y << "Camera1.fx: " << real(k.fx) << "\n";
    y << "Camera1.fy: " << real(k.fy) << "\n";
    y << "Camera1.cx: " << real(k.cx) << "\n";
    y << "Camera1.cy: " << real(k.cy) << "\n";
    const bool distorted = k.k1 != 0 || k.k2 != 0 || k.p1 != 0 || k.p2 != 0;
    if (distorted) {  // leaving these out skips per-keypoint undistortion entirely
        y << "Camera1.k1: " << real(k.k1) << "\n";
        y << "Camera1.k2: " << real(k.k2) << "\n";
        y << "Camera1.p1: " << real(k.p1) << "\n";
        y << "Camera1.p2: " << real(k.p2) << "\n";
    }
    y << "Camera.width: " << k.width << "\n";
    y << "Camera.height: " << k.height << "\n";
    y << "Camera.fps: " << std::max(1, k.fps) << "\n";
    y << "Camera.RGB: 0\n";

    if (usesDepth(c.mode)) {
        y << "Stereo.ThDepth: " << real(c.thDepth) << "\n";
        y << "Stereo.b: " << real(c.depthBaseline) << "\n";
        y << "RGBD.DepthMapFactor: " << real(c.depthMapFactor) << "\n";
    }

    if (usesIMU(c.mode)) {
        y << "IMU.T_b_c1: !!opencv-matrix\n   rows: 4\n   cols: 4\n   dt: f\n   data: [";
        for (int i = 0; i < 16; ++i)
            y << (i ? ", " : "") << real(c.Tbc[i]);
        y << "]\n";
        y << "IMU.InsertKFsWhenLost: " << (c.insertKFsWhenLost ? 1 : 0) << "\n";
        y << "IMU.NoiseGyro: " << real(c.imu.noiseGyro) << "\n";
        y << "IMU.NoiseAcc: " << real(c.imu.noiseAcc) << "\n";
        y << "IMU.GyroWalk: " << real(c.imu.gyroWalk) << "\n";
        y << "IMU.AccWalk: " << real(c.imu.accWalk) << "\n";
        y << "IMU.Frequency: " << real(c.imu.frequency) << "\n";
    }

    y << "ORBextractor.nFeatures: " << c.nFeatures << "\n";
    y << "ORBextractor.scaleFactor: " << real(c.scaleFactor) << "\n";
    y << "ORBextractor.nLevels: " << c.nLevels << "\n";
    y << "ORBextractor.iniThFAST: " << c.iniThFAST << "\n";
    y << "ORBextractor.minThFAST: " << c.minThFAST << "\n";

    // Required by Settings even though there is no Pangolin viewer.
    y << "Viewer.KeyFrameSize: 0.05\nViewer.KeyFrameLineWidth: 1.0\nViewer.GraphLineWidth: 0.9\n"
         "Viewer.PointSize: 2.0\nViewer.CameraSize: 0.08\nViewer.CameraLineWidth: 3.0\n"
         "Viewer.ViewpointX: 0.0\nViewer.ViewpointY: -0.7\nViewer.ViewpointZ: -1.8\nViewer.ViewpointF: 500.0\n";

    if (c.thFarPoints > 0)
        y << "System.thFarPoints: " << real(c.thFarPoints) << "\n";
    y << "loopClosing: " << (c.loopClosing ? 1 : 0) << "\n";
    return y.str();
}

// MARK: - Lifecycle

SlamSession::SlamSession(const SessionConfig& config, const std::string& workDir) : config_(config) {
    ORB_SLAM3::ORBVocabulary* vocabulary = nullptr;
    {
        std::lock_guard<std::mutex> lock(gVocabularyMutex);
        vocabulary = gVocabulary;
    }
    if (!vocabulary)
        throw std::runtime_error("The ORB vocabulary is not loaded yet");

    const std::string yaml = buildSettingsYAML(config_);
    std::string dir = workDir.empty() ? std::string(".") : workDir;
    if (dir.back() != '/')
        dir += '/';
    const std::string settingsPath = dir + "orbslam3_settings.yaml";
    {
        std::ofstream f(settingsPath, std::ios::out | std::ios::trunc);
        if (!f)
            throw std::runtime_error("Cannot write settings to " + settingsPath);
        f << yaml;
    }

    system_.reset(new ORB_SLAM3::System(vocabulary, settingsPath, toSensor(config_.mode)));
}

SlamSession::~SlamSession() {
    std::lock_guard<std::mutex> lock(trackMutex_);
    system_.reset();
}

// MARK: - Tracking

TrackResult SlamSession::trackMonocular(const uint8_t* gray, int width, int height, size_t bytesPerRow,
                                        double timestamp, const ImuSample* imu, size_t imuCount) {
    std::lock_guard<std::mutex> lock(trackMutex_);
    const double t0 = nowMs();
    const cv::Mat image = prepareImage(gray, width, height, bytesPerRow);
    const std::vector<ORB_SLAM3::IMU::Point> points =
        usesIMU(config_.mode) ? toImuPoints(imu, imuCount) : std::vector<ORB_SLAM3::IMU::Point>();
    system_->TrackMonocular(image, timestamp, points);
    return finishTrack(t0);
}

TrackResult SlamSession::trackRGBD(const uint8_t* gray, int width, int height, size_t bytesPerRow,
                                   const float* depth, int depthWidth, int depthHeight, size_t depthBytesPerRow,
                                   double timestamp, const ImuSample* imu, size_t imuCount) {
    std::lock_guard<std::mutex> lock(trackMutex_);
    const double t0 = nowMs();
    const cv::Mat image = prepareImage(gray, width, height, bytesPerRow);
    const cv::Mat rawDepth(depthHeight, depthWidth, CV_32FC1, const_cast<float*>(depth), depthBytesPerRow);
    cv::Mat depthForImage;
    if (depthWidth == image.cols && depthHeight == image.rows)
        depthForImage = rawDepth;  // System::TrackRGBD clones its input
    else  // nearest-neighbour: never invent depth by blending foreground and background
        cv::resize(rawDepth, depthForImage, image.size(), 0, 0, cv::INTER_NEAREST);

    const std::vector<ORB_SLAM3::IMU::Point> points =
        usesIMU(config_.mode) ? toImuPoints(imu, imuCount) : std::vector<ORB_SLAM3::IMU::Point>();
    system_->TrackRGBD(image, depthForImage, timestamp, points);
    return finishTrack(t0);
}

cv::Mat SlamSession::prepareImage(const uint8_t* gray, int width, int height, size_t bytesPerRow) {
    const cv::Mat image(height, width, CV_8UC1, const_cast<uint8_t*>(gray), bytesPerRow);
    if (width == config_.camera.width && height == config_.camera.height)
        return image;  // ORB-SLAM3 clones it
    // The camera delivered a larger frame than the processing size (the intrinsics in the config
    // already refer to the processing size): downscale with area averaging.
    cv::resize(image, scaled_, cv::Size(config_.camera.width, config_.camera.height), 0, 0, cv::INTER_AREA);
    return scaled_;
}

TrackResult SlamSession::finishTrack(double startTime) {
    TrackResult r;
    r.state = system_->GetTrackingState();

    const std::vector<ORB_SLAM3::MapPoint*> mps = system_->GetTrackedMapPoints();
    r.numKeypoints = (int)mps.size();
    for (ORB_SLAM3::MapPoint* mp : mps)
        if (mp) ++r.numTrackedMapPoints;

    // With an IMU, ORB-SLAM3 keeps predicting the pose while "recently lost".
    const bool poseValid = r.state == (int)TrackingState::Ok || r.state == (int)TrackingState::OkKLT ||
                           (r.state == (int)TrackingState::RecentlyLost && usesIMU(config_.mode));
    Sophus::SE3f Twc;
    if (poseValid && system_->GetCurrentCameraPose(Twc)) {
        r.hasPose = true;
        writeColumnMajor(Twc, r.Twc);
    }
    r.trackMs = nowMs() - startTime;
    return r;
}

std::vector<Keypoint> SlamSession::trackedKeypoints() {
    const std::vector<cv::KeyPoint> kps = system_->GetTrackedKeyPointsUn();
    const std::vector<ORB_SLAM3::MapPoint*> mps = system_->GetTrackedMapPoints();
    std::vector<Keypoint> out;
    out.reserve(kps.size());
    for (size_t i = 0; i < kps.size(); ++i) {
        const bool tracked = i < mps.size() && mps[i] != nullptr;
        out.push_back({kps[i].pt.x, kps[i].pt.y, (uint8_t)(tracked ? 1 : 0)});
    }
    return out;
}

void SlamSession::reset() {
    system_->Reset();
}

// MARK: - Map access

void SlamSession::snapshot(MapSnapshot& out, size_t maxPoints) {
    out.points.clear();
    out.keyframes.clear();

    ORB_SLAM3::Atlas* atlas = system_->GetAtlas();
    out.numMaps = atlas->CountMaps();
    out.loopClosures = system_->GetNumLoopClosures();
    out.mapMerges = system_->GetNumMapMerges();
    out.imuInitialized = usesIMU(config_.mode) && system_->IsImuInitialized();

    ORB_SLAM3::Map* map = atlas->GetCurrentMap();
    if (!map) {
        out.mapId = -1;
        out.numKeyFrames = out.numMapPoints = 0;
        return;
    }
    out.mapId = (int)map->GetId();
    out.bigChangeIndex = map->GetLastBigChangeIdx();

    const std::vector<ORB_SLAM3::MapPoint*> mps = map->GetAllMapPoints();
    out.numMapPoints = (int)mps.size();
    const size_t stride = (maxPoints > 0 && mps.size() > maxPoints) ? (mps.size() + maxPoints - 1) / maxPoints : 1;
    out.points.reserve(3 * (mps.size() / stride + 1));
    for (size_t i = 0; i < mps.size(); i += stride) {
        ORB_SLAM3::MapPoint* mp = mps[i];
        if (!mp || mp->isBad())
            continue;
        const Eigen::Vector3f p = mp->GetWorldPos();
        out.points.push_back(p.x());
        out.points.push_back(p.y());
        out.points.push_back(p.z());
    }

    std::vector<ORB_SLAM3::KeyFrame*> kfs = map->GetAllKeyFrames();
    std::sort(kfs.begin(), kfs.end(), ORB_SLAM3::KeyFrame::lId);
    out.numKeyFrames = (int)kfs.size();
    out.keyframes.reserve(16 * kfs.size());
    float m[16];
    for (ORB_SLAM3::KeyFrame* kf : kfs) {
        if (!kf || kf->isBad())
            continue;
        writeColumnMajor(kf->GetPoseInverse(), m);
        out.keyframes.insert(out.keyframes.end(), m, m + 16);
    }
}

bool SlamSession::exportPointCloudPLY(const std::string& path) {
    MapSnapshot snap;
    snapshot(snap, 0);
    std::ofstream f(path, std::ios::out | std::ios::trunc);
    if (!f)
        return false;
    f.imbue(std::locale::classic());
    const size_t nPoints = snap.points.size() / 3;
    const size_t nCams = snap.keyframes.size() / 16;
    f << "ply\nformat ascii 1.0\n";
    f << "comment ORB-SLAM3 map exported by ORB3 iPhone (points: map points, cameras: keyframe centres)\n";
    f << "element vertex " << (nPoints + nCams) << "\n";
    f << "property float x\nproperty float y\nproperty float z\n";
    f << "property uchar red\nproperty uchar green\nproperty uchar blue\n";
    f << "end_header\n";
    f << std::setprecision(7);
    for (size_t i = 0; i < nPoints; ++i)
        f << snap.points[3 * i] << ' ' << snap.points[3 * i + 1] << ' ' << snap.points[3 * i + 2] << " 255 183 197\n";
    for (size_t i = 0; i < nCams; ++i) {
        const float* m = &snap.keyframes[16 * i];
        f << m[12] << ' ' << m[13] << ' ' << m[14] << " 120 220 200\n";
    }
    return (bool)f;
}

bool SlamSession::exportKeyFrameTrajectoryTUM(const std::string& path) {
    ORB_SLAM3::Map* map = system_->GetAtlas()->GetCurrentMap();
    std::ofstream f(path, std::ios::out | std::ios::trunc);
    if (!f)
        return false;
    f.imbue(std::locale::classic());
    f << "# timestamp tx ty tz qx qy qz qw  (camera-to-world, ORB-SLAM3 keyframes of the active map)\n";
    if (!map)
        return (bool)f;
    std::vector<ORB_SLAM3::KeyFrame*> kfs = map->GetAllKeyFrames();
    std::sort(kfs.begin(), kfs.end(), ORB_SLAM3::KeyFrame::lId);
    f << std::fixed;
    for (ORB_SLAM3::KeyFrame* kf : kfs) {
        if (!kf || kf->isBad())
            continue;
        const Sophus::SE3f Twc = kf->GetPoseInverse();
        const Eigen::Quaternionf q = Twc.unit_quaternion();
        const Eigen::Vector3f t = Twc.translation();
        f << std::setprecision(6) << kf->mTimeStamp << std::setprecision(7) << ' ' << t.x() << ' ' << t.y() << ' '
          << t.z() << ' ' << q.x() << ' ' << q.y() << ' ' << q.z() << ' ' << q.w() << '\n';
    }
    return (bool)f;
}

} // namespace toast
