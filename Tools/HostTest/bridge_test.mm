// orb3_bridge_test — drives the app's Objective-C bridge (ORBSlamBridge) on macOS with real
// CVPixelBuffers built from a TUM RGB-D sequence, exactly as the iOS app feeds camera frames:
// 420f bi-planar luma + DepthFloat32 depth maps at the LiDAR's 320x240 resolution.
//
//   orb3_bridge_test <ORBvoc.bin> <tum_sequence_dir> <mono|rgbd> [frames]
//
// Copyright (C) 2026 ORB3 iPhone contributors. Licensed under the GNU GPL v3 (see LICENSE).

#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

#import "ORBSlamBridge.h"

#include <opencv2/imgcodecs.hpp>
#include <opencv2/imgproc.hpp>

#include <fstream>
#include <sstream>
#include <string>
#include <vector>

struct Entry { double t; std::string path; };

static std::vector<Entry> readList(const std::string &file) {
    std::vector<Entry> out;
    std::ifstream f(file);
    std::string line;
    while (std::getline(f, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream ss(line);
        Entry e;
        ss >> e.t >> e.path;
        out.push_back(e);
    }
    return out;
}

static CVPixelBufferRef makeLumaBuffer(const cv::Mat &gray) {
    CVPixelBufferRef pb = NULL;
    NSDictionary *attrs = @{(id)kCVPixelBufferIOSurfacePropertiesKey: @{}};
    CVPixelBufferCreate(kCFAllocatorDefault, gray.cols, gray.rows, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                        (__bridge CFDictionaryRef)attrs, &pb);
    CVPixelBufferLockBaseAddress(pb, 0);
    uint8_t *y = (uint8_t *)CVPixelBufferGetBaseAddressOfPlane(pb, 0);
    const size_t stride = CVPixelBufferGetBytesPerRowOfPlane(pb, 0);
    for (int r = 0; r < gray.rows; ++r) memcpy(y + r * stride, gray.ptr(r), gray.cols);
    uint8_t *uv = (uint8_t *)CVPixelBufferGetBaseAddressOfPlane(pb, 1);
    memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(pb, 1) * CVPixelBufferGetHeightOfPlane(pb, 1));
    CVPixelBufferUnlockBaseAddress(pb, 0);
    return pb;
}

static CVPixelBufferRef makeDepthBuffer(const cv::Mat &meters) {
    CVPixelBufferRef pb = NULL;
    CVPixelBufferCreate(kCFAllocatorDefault, meters.cols, meters.rows, kCVPixelFormatType_DepthFloat32, NULL, &pb);
    CVPixelBufferLockBaseAddress(pb, 0);
    uint8_t *base = (uint8_t *)CVPixelBufferGetBaseAddress(pb);
    const size_t stride = CVPixelBufferGetBytesPerRow(pb);
    for (int r = 0; r < meters.rows; ++r) {
        float *row = (float *)(base + r * stride);
        for (int c = 0; c < meters.cols; ++c) {
            const float d = meters.at<float>(r, c);
            row[c] = d > 0 ? d : NAN;  // AVFoundation marks holes with NaN
        }
    }
    CVPixelBufferUnlockBaseAddress(pb, 0);
    return pb;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 4) {
            fprintf(stderr, "usage: orb3_bridge_test <ORBvoc.bin> <tum_dir> <mono|rgbd> [frames]\n");
            return 2;
        }
        NSString *voc = @(argv[1]);
        const std::string seq = argv[2];
        const bool rgbd = std::string(argv[3]) == "rgbd";
        const int maxFrames = argc > 4 ? atoi(argv[4]) : 100000;

        NSError *error = nil;
        if (![ORBSlamBridge loadVocabularyAtPath:voc error:&error]) {
            fprintf(stderr, "vocabulary: %s\n", error.localizedDescription.UTF8String);
            return 1;
        }

        ORBSessionConfig *config = [[ORBSessionConfig alloc] init];
        config.mode = rgbd ? ORBSensorModeRGBD : ORBSensorModeMonocular;
        config.fx = 517.306408f; config.fy = 516.469215f; config.cx = 318.643040f; config.cy = 255.313989f;
        config.k1 = 0.262383f; config.k2 = -0.953104f; config.p1 = -0.005358f; config.p2 = 0.002628f;
        config.width = 640; config.height = 480; config.fps = 30;

        ORBSlamBridge *bridge = [[ORBSlamBridge alloc] initWithConfig:config
                                                        workDirectory:NSTemporaryDirectory()
                                                                error:&error];
        if (!bridge) {
            fprintf(stderr, "bridge: %s\n", error.localizedDescription.UTF8String);
            return 1;
        }

        const auto rgb = readList(seq + "/rgb.txt");
        const auto depth = readList(seq + "/depth.txt");
        int ok = 0, n = 0, withPose = 0;
        for (const Entry &e : rgb) {
            if (n >= maxFrames) break;
            @autoreleasepool {
                cv::Mat gray = cv::imread(seq + "/" + e.path, cv::IMREAD_GRAYSCALE);
                CVPixelBufferRef image = makeLumaBuffer(gray);
                ORBTrackResult r;
                if (rgbd) {
                    const Entry *best = nullptr;
                    for (const Entry &d : depth)
                        if (std::abs(d.t - e.t) < 0.02 && (!best || std::abs(d.t - e.t) < std::abs(best->t - e.t))) best = &d;
                    if (!best) { CVPixelBufferRelease(image); continue; }
                    cv::Mat raw = cv::imread(seq + "/" + best->path, cv::IMREAD_UNCHANGED), meters, small;
                    raw.convertTo(meters, CV_32F, 1.0 / 5000.0);
                    cv::resize(meters, small, cv::Size(320, 240), 0, 0, cv::INTER_NEAREST);
                    CVPixelBufferRef depthBuffer = makeDepthBuffer(small);
                    r = [bridge trackPixelBuffer:image depth:depthBuffer timestamp:e.t imu:NULL imuCount:0];
                    CVPixelBufferRelease(depthBuffer);
                } else {
                    r = [bridge trackPixelBuffer:image timestamp:e.t imu:NULL imuCount:0];
                }
                CVPixelBufferRelease(image);
                ++n;
                if (r.state == ORBTrackingStateOK) ++ok;
                if (r.hasPose) ++withPose;
                if (n % 200 == 0) {
                    NSData *kps = [bridge trackedKeypoints];
                    ORBMapSnapshot *s = [bridge snapshotWithMaxPoints:2000];
                    printf("frame %d state %ld | kps %lu | map %ld: %ld KFs %ld MPs, sent %lu pts %lu KF poses | t=(%.3f %.3f %.3f)\n",
                           n, (long)r.state, (unsigned long)(kps.length / sizeof(ORBKeypoint)), (long)s.mapId,
                           (long)s.numKeyFrames, (long)s.numMapPoints, (unsigned long)(s.points.length / 12),
                           (unsigned long)(s.keyframes.length / 64), r.cameraToWorld.columns[3][0],
                           r.cameraToWorld.columns[3][1], r.cameraToWorld.columns[3][2]);
                }
            }
        }
        printf("frames %d, OK %d, with pose %d\n", n, ok, withPose);

        NSString *dir = NSTemporaryDirectory();
        BOOL ply = [bridge exportPointCloudToPath:[dir stringByAppendingPathComponent:@"bridge_map.ply"]];
        BOOL traj = [bridge exportTrajectoryToPath:[dir stringByAppendingPathComponent:@"bridge_traj.txt"]];
        printf("export ply %d traj %d\n", ply, traj);

        [bridge shutdown];
        ORBTrackResult after = [bridge trackPixelBuffer:makeLumaBuffer(cv::Mat(480, 640, CV_8U, cv::Scalar(0)))
                                              timestamp:1e9 imu:NULL imuCount:0];
        printf("after shutdown: state %ld (expect -1)\n", (long)after.state);
        return (ok > n / 2 && after.state == ORBTrackingStateSystemNotReady) ? 0 : 1;
    }
}
