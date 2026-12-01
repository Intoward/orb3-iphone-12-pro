// ORBSlamBridge — Objective-C interface over the C++ SlamSession, imported into Swift through the
// bridging header. This header must stay free of C++ so Swift can read it.
//
// Copyright (C) 2026 ORB3 iPhone contributors. Licensed under the GNU GPL v3 (see LICENSE).

#import <Foundation/Foundation.h>
#import <CoreVideo/CoreVideo.h>
#import <simd/simd.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ORBSensorMode) {
    ORBSensorModeMonocular NS_SWIFT_NAME(monocular) = 0,
    ORBSensorModeMonocularInertial NS_SWIFT_NAME(monocularInertial) = 1,
    ORBSensorModeRGBD NS_SWIFT_NAME(rgbd) = 2,
    ORBSensorModeRGBDInertial NS_SWIFT_NAME(rgbdInertial) = 3,
};

/// Mirrors ORB_SLAM3::Tracking::eTrackingState.
typedef NS_ENUM(NSInteger, ORBTrackingState) {
    ORBTrackingStateSystemNotReady NS_SWIFT_NAME(systemNotReady) = -1,
    ORBTrackingStateNoImagesYet NS_SWIFT_NAME(noImagesYet) = 0,
    ORBTrackingStateNotInitialized NS_SWIFT_NAME(notInitialized) = 1,
    ORBTrackingStateOK NS_SWIFT_NAME(ok) = 2,
    ORBTrackingStateRecentlyLost NS_SWIFT_NAME(recentlyLost) = 3,
    ORBTrackingStateLost NS_SWIFT_NAME(lost) = 4,
    ORBTrackingStateOKKLT NS_SWIFT_NAME(okKLT) = 5,
};

/// One IMU measurement in the body (device) frame.
typedef struct {
    double t;                 ///< seconds, same clock as the frame timestamps
    float ax, ay, az;         ///< specific force, m/s^2
    float gx, gy, gz;         ///< angular velocity, rad/s
} ORBImuSample;

typedef struct {
    float x, y;               ///< pixels in the processed image (native landscape orientation)
    uint8_t tracked;          ///< 1 if matched to a map point
    uint8_t padding[3];
} ORBKeypoint;

typedef struct {
    ORBTrackingState state;
    bool hasPose;             // C bool so Swift sees Bool (BOOL in a struct imports as ObjCBool)
    simd_float4x4 cameraToWorld; ///< Twc
    int32_t numKeypoints;
    int32_t numTrackedMapPoints;
    double trackMilliseconds;
} ORBTrackResult;

@interface ORBSessionConfig : NSObject
@property (nonatomic) ORBSensorMode mode;
/// Pinhole intrinsics in pixels of the processing size (width x height).
@property (nonatomic) float fx, fy, cx, cy;
@property (nonatomic) float k1, k2, p1, p2;
@property (nonatomic) int32_t width, height, fps;
@property (nonatomic) int32_t nFeatures;
@property (nonatomic) float scaleFactor;
@property (nonatomic) int32_t nLevels, iniThFAST, minThFAST;
@property (nonatomic) float noiseGyro, noiseAcc, gyroWalk, accWalk, imuFrequency;
/// Camera -> body (IMU) transform, T_b_c.
@property (nonatomic) simd_float4x4 cameraToBody;
@property (nonatomic) float depthBaseline, thDepth;
@property (nonatomic) BOOL loopClosing;
@end

@interface ORBMapSnapshot : NSObject
/// Packed float xyz triplets (world frame).
@property (nonatomic, readonly) NSData *points;
/// Packed simd_float4x4 camera->world poses of the keyframes, oldest first.
@property (nonatomic, readonly) NSData *keyframes;
@property (nonatomic, readonly) NSInteger numMaps, mapId, numKeyFrames, numMapPoints, bigChangeIndex;
@property (nonatomic, readonly) NSInteger numLoopClosures, numMapMerges;
@property (nonatomic, readonly) BOOL imuInitialized;
@end

@interface ORBSlamBridge : NSObject

/// Loads the ORB vocabulary once per process (ORBvoc.bin or ORBvoc.txt). Thread-safe, blocking.
+ (BOOL)loadVocabularyAtPath:(NSString *)path error:(NSError **)error NS_SWIFT_NAME(loadVocabulary(atPath:));
@property (class, nonatomic, readonly) BOOL vocabularyLoaded;

- (nullable instancetype)initWithConfig:(ORBSessionConfig *)config
                          workDirectory:(NSString *)workDirectory
                                  error:(NSError **)error NS_DESIGNATED_INITIALIZER NS_SWIFT_NAME(init(config:workDirectory:));
- (instancetype)init NS_UNAVAILABLE;

/// Tracks the luma plane of a bi-planar YUV (or 8-bit grayscale) pixel buffer.
- (ORBTrackResult)trackPixelBuffer:(CVPixelBufferRef)pixelBuffer
                         timestamp:(double)timestamp
                               imu:(const ORBImuSample *_Nullable)imu
                          imuCount:(NSInteger)imuCount NS_SWIFT_NAME(track(pixelBuffer:timestamp:imu:imuCount:));

/// Same as above plus a DepthFloat32 depth map in metres (any resolution, same aspect ratio).
- (ORBTrackResult)trackPixelBuffer:(CVPixelBufferRef)pixelBuffer
                             depth:(CVPixelBufferRef)depthBuffer
                         timestamp:(double)timestamp
                               imu:(const ORBImuSample *_Nullable)imu
                          imuCount:(NSInteger)imuCount NS_SWIFT_NAME(track(pixelBuffer:depth:timestamp:imu:imuCount:));

/// Keypoints of the last tracked frame as packed ORBKeypoint structs.
- (NSData *)trackedKeypoints NS_SWIFT_NAME(trackedKeypoints());

- (ORBMapSnapshot *)snapshotWithMaxPoints:(NSInteger)maxPoints NS_SWIFT_NAME(snapshot(maxPoints:));

/// Starts a fresh map (applied before the next frame).
- (void)reset;

- (BOOL)exportPointCloudToPath:(NSString *)path NS_SWIFT_NAME(exportPointCloud(toPath:));
- (BOOL)exportTrajectoryToPath:(NSString *)path NS_SWIFT_NAME(exportTrajectory(toPath:));

/// Stops ORB-SLAM3's threads and frees the map. Blocking; call off the main thread. After this
/// every tracking call returns ORBTrackingStateSystemNotReady.
- (void)shutdown;

@end

NS_ASSUME_NONNULL_END
