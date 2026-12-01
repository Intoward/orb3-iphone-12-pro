// orb3_tum — runs the app's SlamSession on a TUM RGB-D sequence and reports accuracy.
//
//   orb3_tum <vocabulary> <sequence_dir> <mono|rgbd> [max_frames] [sessions]
//
// For rgbd the depth image is first downsampled to 320x240 float metres to mimic the iPhone's
// LiDAR depth map, which exercises the same resize path as the app. Keyframe trajectories are
// aligned to groundtruth.txt (SE3 for rgbd, Sim3 for mono) and the ATE RMSE is printed.
// `sessions` > 1 destroys and recreates the session to test teardown (use with -DORB3_ASAN=ON).
//
// Copyright (C) 2026 ORB3 iPhone contributors. Licensed under the GNU GPL v3 (see LICENSE).

#include "SlamSession.hpp"

#include <Eigen/Geometry>
#include <opencv2/imgcodecs.hpp>
#include <opencv2/imgproc.hpp>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

struct Entry {
    double t;
    std::string path;
};

static std::vector<Entry> readList(const std::string& file) {
    std::vector<Entry> out;
    std::ifstream f(file);
    std::string line;
    while (std::getline(f, line)) {
        if (line.empty() || line[0] == '#')
            continue;
        std::istringstream ss(line);
        Entry e;
        ss >> e.t >> e.path;
        out.push_back(e);
    }
    return out;
}

static std::map<double, Eigen::Vector3d> readGroundTruth(const std::string& file) {
    std::map<double, Eigen::Vector3d> gt;
    std::ifstream f(file);
    std::string line;
    while (std::getline(f, line)) {
        if (line.empty() || line[0] == '#')
            continue;
        std::istringstream ss(line);
        double t, x, y, z;
        ss >> t >> x >> y >> z;
        gt[t] = Eigen::Vector3d(x, y, z);
    }
    return gt;
}

static const Entry* nearest(const std::vector<Entry>& list, double t, double maxDt) {
    const Entry* best = nullptr;
    double bestDt = maxDt;
    for (const Entry& e : list) {
        const double dt = std::abs(e.t - t);
        if (dt < bestDt) {
            bestDt = dt;
            best = &e;
        }
    }
    return best;
}

static double ateRmse(const std::string& trajectoryFile, const std::map<double, Eigen::Vector3d>& gt, bool withScale,
                      int& matched, double& scale) {
    std::vector<Eigen::Vector3d> est, ref;
    std::ifstream f(trajectoryFile);
    std::string line;
    while (std::getline(f, line)) {
        if (line.empty() || line[0] == '#')
            continue;
        std::istringstream ss(line);
        double t, x, y, z;
        ss >> t >> x >> y >> z;
        auto it = gt.lower_bound(t);
        if (it == gt.end())
            continue;
        if (it != gt.begin()) {
            auto prev = std::prev(it);
            if (std::abs(prev->first - t) < std::abs(it->first - t))
                it = prev;
        }
        if (std::abs(it->first - t) > 0.02)
            continue;
        est.emplace_back(x, y, z);
        ref.push_back(it->second);
    }
    matched = (int)est.size();
    if (est.size() < 3)
        return -1;
    Eigen::Matrix3Xd A(3, est.size()), B(3, ref.size());
    for (size_t i = 0; i < est.size(); ++i) {
        A.col(i) = est[i];
        B.col(i) = ref[i];
    }
    const Eigen::Matrix4d T = Eigen::umeyama(A, B, withScale);
    scale = T.block<3, 3>(0, 0).col(0).norm();
    double sum = 0;
    for (size_t i = 0; i < est.size(); ++i) {
        const Eigen::Vector3d p = T.block<3, 3>(0, 0) * A.col(i) + T.block<3, 1>(0, 3);
        sum += (p - B.col(i)).squaredNorm();
    }
    return std::sqrt(sum / est.size());
}

int main(int argc, char** argv) {
    if (argc < 4) {
        std::cerr << "usage: orb3_tum <vocabulary> <sequence_dir> <mono|rgbd> [max_frames] [sessions]\n";
        return 2;
    }
    const std::string vocPath = argv[1];
    const std::string seq = argv[2];
    const std::string modeName = argv[3];
    const int maxFrames = argc > 4 ? std::atoi(argv[4]) : 100000;
    const int sessions = argc > 5 ? std::atoi(argv[5]) : 1;
    const bool rgbd = modeName == "rgbd";

    std::string error;
    if (!toast::SlamSession::loadVocabulary(vocPath, error)) {
        std::cerr << error << "\n";
        return 1;
    }

    const std::vector<Entry> rgb = readList(seq + "/rgb.txt");
    const std::vector<Entry> depth = readList(seq + "/depth.txt");
    const auto gt = readGroundTruth(seq + "/groundtruth.txt");
    if (rgb.empty()) {
        std::cerr << "no frames in " << seq << "\n";
        return 1;
    }

    toast::SessionConfig cfg;
    cfg.mode = rgbd ? toast::SensorMode::RGBD : toast::SensorMode::Monocular;
    // TUM freiburg1 calibration (k3 omitted).
    cfg.camera.fx = 517.306408f;
    cfg.camera.fy = 516.469215f;
    cfg.camera.cx = 318.643040f;
    cfg.camera.cy = 255.313989f;
    cfg.camera.k1 = 0.262383f;
    cfg.camera.k2 = -0.953104f;
    cfg.camera.p1 = -0.005358f;
    cfg.camera.p2 = 0.002628f;
    cfg.camera.width = 640;
    cfg.camera.height = 480;
    cfg.camera.fps = 30;
    cfg.nFeatures = 1000;

    int exitCode = 0;
    for (int s = 0; s < sessions; ++s) {
        std::cout << "=== session " << (s + 1) << "/" << sessions << " (" << modeName << ")\n";
        std::unique_ptr<toast::SlamSession> session(new toast::SlamSession(cfg, "."));

        int counts[7] = {0};
        double totalMs = 0;
        int n = 0;
        for (const Entry& e : rgb) {
            if (n >= maxFrames)
                break;
            const cv::Mat gray = cv::imread(seq + "/" + e.path, cv::IMREAD_GRAYSCALE);
            if (gray.empty())
                continue;
            toast::TrackResult r;
            if (rgbd) {
                const Entry* d = nearest(depth, e.t, 0.02);
                if (!d)
                    continue;
                const cv::Mat raw = cv::imread(seq + "/" + d->path, cv::IMREAD_UNCHANGED);
                cv::Mat meters, small;
                raw.convertTo(meters, CV_32F, 1.0 / 5000.0);
                cv::resize(meters, small, cv::Size(320, 240), 0, 0, cv::INTER_NEAREST);
                r = session->trackRGBD(gray.data, gray.cols, gray.rows, gray.step, (const float*)small.data, small.cols,
                                       small.rows, small.step, e.t, nullptr, 0);
            } else {
                r = session->trackMonocular(gray.data, gray.cols, gray.rows, gray.step, e.t, nullptr, 0);
            }
            counts[std::min(6, std::max(0, r.state + 1))]++;
            totalMs += r.trackMs;
            ++n;
            if (n % 100 == 0) {
                toast::MapSnapshot snap;
                session->snapshot(snap, 5000);
                std::printf("frame %4d state %d pose %d kps %4d tracked %4d | map %d: %d KFs %d MPs (sent %zu pts)\n", n,
                            r.state, (int)r.hasPose, r.numKeypoints, r.numTrackedMapPoints, snap.mapId, snap.numKeyFrames,
                            snap.numMapPoints, snap.points.size() / 3);
            }
        }

        std::printf("frames %d, mean track %.1f ms | states: notReady %d, noImages %d, notInit %d, OK %d, recentlyLost %d, lost %d\n",
                    n, totalMs / std::max(1, n), counts[0], counts[1], counts[2], counts[3], counts[4], counts[5]);

        const std::string trajFile = "host_" + modeName + "_kf_traj.txt";
        session->exportKeyFrameTrajectoryTUM(trajFile);
        session->exportPointCloudPLY("host_" + modeName + "_map.ply");
        int matched = 0;
        double scale = 1;
        const double ate = ateRmse(trajFile, gt, !rgbd, matched, scale);
        std::printf("keyframes matched to ground truth: %d, ATE RMSE %.4f m (alignment scale %.3f)\n", matched, ate, scale);
        if (ate < 0 || counts[3] < n / 2)
            exitCode = 1;

        session.reset();  // exercises System::~System()
        std::cout << "session destroyed cleanly\n";
    }
    return exitCode;
}
