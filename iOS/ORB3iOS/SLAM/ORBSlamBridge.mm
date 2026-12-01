// ORBSlamBridge — see ORBSlamBridge.h.
//
// Copyright (C) 2026 ORB3 iPhone contributors. Licensed under the GNU GPL v3 (see LICENSE).

// C++ (OpenCV) headers first: some OpenCV headers clash with Objective-C macros such as NO/YES
// when they are included after Foundation.
#include "SlamSession.hpp"

#include <exception>
#include <memory>
#include <mutex>
#include <vector>

#import "ORBSlamBridge.h"

static NSString *const ORBSlamErrorDomain = @"ORBSlamBridge";

static NSError *ORBMakeError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:ORBSlamErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey: message}];
}

static ORBTrackResult ORBConvertResult(const toast::TrackResult &r) {
    ORBTrackResult out;
    out.state = (ORBTrackingState)r.state;
    out.hasPose = r.hasPose;
    memcpy(&out.cameraToWorld, r.Twc, sizeof(float) * 16);  // both column-major
    out.numKeypoints = r.numKeypoints;
    out.numTrackedMapPoints = r.numTrackedMapPoints;
    out.trackMilliseconds = r.trackMs;
    return out;
}

static ORBTrackResult ORBNotReadyResult(void) {
    ORBTrackResult out;
    memset(&out, 0, sizeof(out));
    out.state = ORBTrackingStateSystemNotReady;
    out.cameraToWorld = matrix_identity_float4x4;
    return out;
}

// MARK: - ORBSessionConfig

@implementation ORBSessionConfig

- (instancetype)init {
    if ((self = [super init])) {
        toast::SessionConfig d;
        _mode = ORBSensorModeMonocular;
        _width = 640;
        _height = 480;
        _fps = 30;
        _nFeatures = d.nFeatures;
        _scaleFactor = d.scaleFactor;
        _nLevels = d.nLevels;
        _iniThFAST = d.iniThFAST;
        _minThFAST = d.minThFAST;
        _noiseGyro = d.imu.noiseGyro;
        _noiseAcc = d.imu.noiseAcc;
        _gyroWalk = d.imu.gyroWalk;
        _accWalk = d.imu.accWalk;
        _imuFrequency = d.imu.frequency;
        _cameraToBody = matrix_identity_float4x4;
        _depthBaseline = d.depthBaseline;
        _thDepth = d.thDepth;
        _loopClosing = YES;
    }
    return self;
}

- (toast::SessionConfig)cppConfig {
    toast::SessionConfig c;
    c.mode = (toast::SensorMode)self.mode;
    c.camera.fx = self.fx;
    c.camera.fy = self.fy;
    c.camera.cx = self.cx;
    c.camera.cy = self.cy;
    c.camera.k1 = self.k1;
    c.camera.k2 = self.k2;
    c.camera.p1 = self.p1;
    c.camera.p2 = self.p2;
    c.camera.width = self.width;
    c.camera.height = self.height;
    c.camera.fps = self.fps;
    c.nFeatures = self.nFeatures;
    c.scaleFactor = self.scaleFactor;
    c.nLevels = self.nLevels;
    c.iniThFAST = self.iniThFAST;
    c.minThFAST = self.minThFAST;
    c.imu.noiseGyro = self.noiseGyro;
    c.imu.noiseAcc = self.noiseAcc;
    c.imu.gyroWalk = self.gyroWalk;
    c.imu.accWalk = self.accWalk;
    c.imu.frequency = self.imuFrequency;
    // simd matrices are column-major; SessionConfig::Tbc is row-major.
    const simd_float4x4 T = self.cameraToBody;
    for (int r = 0; r < 4; ++r)
        for (int col = 0; col < 4; ++col)
            c.Tbc[r * 4 + col] = T.columns[col][r];
    c.depthBaseline = self.depthBaseline;
    c.thDepth = self.thDepth;
    c.loopClosing = self.loopClosing;
    return c;
}

@end

// MARK: - ORBMapSnapshot

@interface ORBMapSnapshot ()
@property (nonatomic, readwrite) NSData *points;
@property (nonatomic, readwrite) NSData *keyframes;
@property (nonatomic, readwrite) NSInteger numMaps, mapId, numKeyFrames, numMapPoints, bigChangeIndex;
@property (nonatomic, readwrite) NSInteger numLoopClosures, numMapMerges;
@property (nonatomic, readwrite) BOOL imuInitialized;
@end

@implementation ORBMapSnapshot
@end

// MARK: - ORBSlamBridge

@implementation ORBSlamBridge {
    std::mutex _mutex;
    std::shared_ptr<toast::SlamSession> _session;
}

+ (BOOL)loadVocabularyAtPath:(NSString *)path error:(NSError **)error {
    std::string message;
    if (toast::SlamSession::loadVocabulary(path.fileSystemRepresentation, message))
        return YES;
    if (error)
        *error = ORBMakeError(1, [NSString stringWithUTF8String:message.c_str()] ?: @"Could not load the vocabulary");
    return NO;
}

+ (BOOL)vocabularyLoaded {
    return toast::SlamSession::isVocabularyLoaded();
}

- (instancetype)initWithConfig:(ORBSessionConfig *)config workDirectory:(NSString *)workDirectory error:(NSError **)error {
    if ((self = [super init])) {
        try {
            _session = std::make_shared<toast::SlamSession>([config cppConfig], std::string(workDirectory.fileSystemRepresentation));
        } catch (const std::exception &e) {
            if (error)
                *error = ORBMakeError(2, [NSString stringWithUTF8String:e.what()] ?: @"ORB-SLAM3 failed to start");
            return nil;
        } catch (...) {
            if (error)
                *error = ORBMakeError(2, @"ORB-SLAM3 failed to start");
            return nil;
        }
    }
    return self;
}

- (void)dealloc {
    [self shutdown];
}

/// Keeps the session alive for the duration of one call even if -shutdown runs concurrently.
- (std::shared_ptr<toast::SlamSession>)currentSession {
    std::lock_guard<std::mutex> lock(_mutex);
    return _session;
}

- (ORBTrackResult)trackPixelBuffer:(CVPixelBufferRef)pixelBuffer
                         timestamp:(double)timestamp
                               imu:(const ORBImuSample *)imu
                          imuCount:(NSInteger)imuCount {
    auto session = [self currentSession];
    if (!session)
        return ORBNotReadyResult();

    static_assert(sizeof(ORBImuSample) == sizeof(toast::ImuSample), "IMU sample layouts must match");
    ORBTrackResult result = ORBNotReadyResult();
    CVPixelBufferLockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
    const bool planar = CVPixelBufferIsPlanar(pixelBuffer);
    const uint8_t *luma = (const uint8_t *)(planar ? CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0)
                                                   : CVPixelBufferGetBaseAddress(pixelBuffer));
    const int width = (int)(planar ? CVPixelBufferGetWidthOfPlane(pixelBuffer, 0) : CVPixelBufferGetWidth(pixelBuffer));
    const int height = (int)(planar ? CVPixelBufferGetHeightOfPlane(pixelBuffer, 0) : CVPixelBufferGetHeight(pixelBuffer));
    const size_t stride = planar ? CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0) : CVPixelBufferGetBytesPerRow(pixelBuffer);
    if (luma) {
        try {
            result = ORBConvertResult(session->trackMonocular(luma, width, height, stride, timestamp,
                                                              (const toast::ImuSample *)imu, (size_t)MAX(imuCount, 0)));
        } catch (const std::exception &e) {
            NSLog(@"[ORBSlamBridge] tracking failed: %s", e.what());
        }
    }
    CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
    return result;
}

- (ORBTrackResult)trackPixelBuffer:(CVPixelBufferRef)pixelBuffer
                             depth:(CVPixelBufferRef)depthBuffer
                         timestamp:(double)timestamp
                               imu:(const ORBImuSample *)imu
                          imuCount:(NSInteger)imuCount {
    auto session = [self currentSession];
    if (!session)
        return ORBNotReadyResult();
    if (CVPixelBufferGetPixelFormatType(depthBuffer) != kCVPixelFormatType_DepthFloat32) {
        NSLog(@"[ORBSlamBridge] depth buffer must be kCVPixelFormatType_DepthFloat32");
        return ORBNotReadyResult();
    }

    ORBTrackResult result = ORBNotReadyResult();
    CVPixelBufferLockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferLockBaseAddress(depthBuffer, kCVPixelBufferLock_ReadOnly);
    const bool planar = CVPixelBufferIsPlanar(pixelBuffer);
    const uint8_t *luma = (const uint8_t *)(planar ? CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0)
                                                   : CVPixelBufferGetBaseAddress(pixelBuffer));
    const int width = (int)(planar ? CVPixelBufferGetWidthOfPlane(pixelBuffer, 0) : CVPixelBufferGetWidth(pixelBuffer));
    const int height = (int)(planar ? CVPixelBufferGetHeightOfPlane(pixelBuffer, 0) : CVPixelBufferGetHeight(pixelBuffer));
    const size_t stride = planar ? CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0) : CVPixelBufferGetBytesPerRow(pixelBuffer);
    const float *depth = (const float *)CVPixelBufferGetBaseAddress(depthBuffer);
    const int depthWidth = (int)CVPixelBufferGetWidth(depthBuffer);
    const int depthHeight = (int)CVPixelBufferGetHeight(depthBuffer);
    const size_t depthStride = CVPixelBufferGetBytesPerRow(depthBuffer);
    if (luma && depth) {
        try {
            result = ORBConvertResult(session->trackRGBD(luma, width, height, stride, depth, depthWidth, depthHeight,
                                                         depthStride, timestamp, (const toast::ImuSample *)imu,
                                                         (size_t)MAX(imuCount, 0)));
        } catch (const std::exception &e) {
            NSLog(@"[ORBSlamBridge] tracking failed: %s", e.what());
        }
    }
    CVPixelBufferUnlockBaseAddress(depthBuffer, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
    return result;
}

- (NSData *)trackedKeypoints {
    auto session = [self currentSession];
    if (!session)
        return [NSData data];
    const std::vector<toast::Keypoint> kps = session->trackedKeypoints();
    NSMutableData *data = [NSMutableData dataWithLength:kps.size() * sizeof(ORBKeypoint)];
    ORBKeypoint *out = (ORBKeypoint *)data.mutableBytes;
    for (size_t i = 0; i < kps.size(); ++i) {
        out[i].x = kps[i].x;
        out[i].y = kps[i].y;
        out[i].tracked = kps[i].tracked;
    }
    return data;
}

- (ORBMapSnapshot *)snapshotWithMaxPoints:(NSInteger)maxPoints {
    ORBMapSnapshot *snapshot = [[ORBMapSnapshot alloc] init];
    snapshot.points = [NSData data];
    snapshot.keyframes = [NSData data];
    snapshot.mapId = -1;
    auto session = [self currentSession];
    if (!session)
        return snapshot;

    toast::MapSnapshot s;
    try {
        session->snapshot(s, (size_t)MAX(maxPoints, 0));
    } catch (const std::exception &e) {
        NSLog(@"[ORBSlamBridge] snapshot failed: %s", e.what());
        return snapshot;
    }
    snapshot.points = [NSData dataWithBytes:s.points.data() length:s.points.size() * sizeof(float)];
    snapshot.keyframes = [NSData dataWithBytes:s.keyframes.data() length:s.keyframes.size() * sizeof(float)];
    snapshot.numMaps = s.numMaps;
    snapshot.mapId = s.mapId;
    snapshot.numKeyFrames = s.numKeyFrames;
    snapshot.numMapPoints = s.numMapPoints;
    snapshot.bigChangeIndex = s.bigChangeIndex;
    snapshot.numLoopClosures = s.loopClosures;
    snapshot.numMapMerges = s.mapMerges;
    snapshot.imuInitialized = s.imuInitialized ? YES : NO;
    return snapshot;
}

- (void)reset {
    auto session = [self currentSession];
    if (session)
        session->reset();
}

- (BOOL)exportPointCloudToPath:(NSString *)path {
    auto session = [self currentSession];
    try {
        return session && session->exportPointCloudPLY(path.fileSystemRepresentation);
    } catch (...) {
        return NO;
    }
}

- (BOOL)exportTrajectoryToPath:(NSString *)path {
    auto session = [self currentSession];
    try {
        return session && session->exportKeyFrameTrajectoryTUM(path.fileSystemRepresentation);
    } catch (...) {
        return NO;
    }
}

- (void)shutdown {
    std::shared_ptr<toast::SlamSession> session;
    {
        std::lock_guard<std::mutex> lock(_mutex);
        session.swap(_session);
    }
    // The session is destroyed here, or when the last in-flight call releases it.
    session.reset();
}

@end
