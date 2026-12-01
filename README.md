<p align="center">
  <img src="docs/app-icon.png" width="160" alt="Toast SLAM app icon: Tosuto-chan, a kawaii French toast">
</p>

<h1 align="center">Toast SLAM ✦ トーストSLAM</h1>

<p align="center">
  <b>ORB-SLAM3 running live on the iPhone 12 Pro</b>: rear camera, IMU and LiDAR.<br>
  With Tosuto-chan, a slightly anxious slice of French toast, cheering you on.
</p>

<p align="center"><img src="docs/mascot-moods.png" width="640" alt="Tosuto-chan's moods: sleepy, curious, happy, worried, excited"></p>

A personal, non-commercial iOS app that runs the full
[ORB-SLAM3](https://github.com/UZ-SLAMLab/ORB_SLAM3) visual(-inertial) SLAM system on the phone and
draws the map as it is built. It is not on the App Store; you build it yourself with Xcode.

## Features

* **Four ORB-SLAM3 sensor modes**, matched to the iPhone 12 Pro's sensors:

  | Mode | ORB-SLAM3 sensor | Sensors | Scale |
  | --- | --- | --- | --- |
  | Mono | `MONOCULAR` | wide camera | arbitrary |
  | Mono + IMU | `IMU_MONOCULAR` | wide camera + gyro/accelerometer | metric once the IMU is initialised |
  | LiDAR | `RGBD` | wide camera + LiDAR depth | metric, starts instantly |
  | LiDAR + IMU | `IMU_RGBD` | all three | metric |

* Live camera view with ORB keypoints (mint = matched to the map, pink = new).
* Live 3D map in Metal: points coloured by height, keyframe trajectory, current camera frustum;
  drag to orbit, pinch to zoom, two-finger drag to pan, double-tap to recentre.
* Loop closing and map merging, with a celebration from Tosuto-chan when they happen.
* Export the map (`.ply` point cloud), keyframe trajectory (TUM format) and session info; files also
  show up in the Files app under *Toast SLAM › Exports*.
* Japanese Y2K / lo-fi UI: strawberry-milk pastels, retro desktop windows, sticker shadows and
  sparkles.

## Requirements

* A Mac with **Xcode 16 or newer** and the iOS SDK (Xcode 26 recommended).
* An **iPhone 12 Pro / Pro Max** (any iPhone with a LiDAR scanner works; others get the two
  camera-only modes) on **iOS 17 or newer**, with
  [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) on.
* [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and Python 3.
* An Apple ID for code signing. A free account works, but the app then has to be reinstalled every 7 days.

## Build & run

```sh
git clone https://github.com/Intoward/orb3-iphone-12-pro.git
cd orb3-iphone-12-pro
scripts/bootstrap.sh      # OpenCV 4.14 iOS framework, Eigen 3.4, ORBvoc.bin (all checksum-pinned)
xcodegen generate
open ORB3iOS.xcodeproj
```

In Xcode: select the **ORB3iOS** target › *Signing & Capabilities* › choose your team (change the
bundle identifier if Xcode asks), pick your iPhone as the run destination and press ⌘R. The app is
device-only. The simulator has no camera, and the prebuilt OpenCV framework has no arm64 simulator
slice.

`bootstrap.sh` downloads about 120 MB into `Vendor/` (git-ignored) and converts ORB-SLAM3's
145 MB text vocabulary into a 49 MB binary file that loads in well under a second.

## Using it

1. Pick a flavour. **LiDAR** is the most robust and starts immediately. **Mono + IMU** gives metric
   scale without LiDAR but needs some motion first.
2. Tap **Start mapping**. The phone stays in portrait and the camera locks focus after about a second.
3. Initialisation:
   * *Mono*: slide the phone sideways ~20 cm while looking at a textured scene.
   * *Mono + IMU*: same, then keep moving gently (small figure-8s) until the HUD shows
     **IMU ✓ metric**. This takes a few seconds.
   * *LiDAR*: point at something within ~4 m.
4. Move smoothly, avoid blank walls, and revisit places so loops can close.
   If Tosuto-chan gets lost (>_<), go back to a place you already mapped or tap ↺ to reset.
5. Tap the share button to export, ✕ to stop.

## How it works

```
AVCaptureSession (420f 640×480 @30 fps, + LiDAR depth)   CoreMotion device motion @100 Hz
        │  CapturedFrame (host-clock timestamp, intrinsics)          │  ORBImuSample (body frame)
        └──────────────────────────────┬─────────────────────────────┘
                              SLAMEngine (Swift, own queues)
                                       │  luma plane + IMU since last frame (+ depth)
                              ORBSlamBridge (Objective-C++)
                                       │
                              SlamSession (portable C++)  ── also driven by Tools/HostTest on macOS
                                       │
                              ORB_SLAM3::System ── Tracking · LocalMapping · LoopClosing threads
                                       │
              snapshots (~3 Hz) → MapModel → MapRenderer (Metal)    status (15 Hz) → SwiftUI
```

### iPhone 12 Pro specifics

* **Camera**: the 4:3 full-field-of-view 640×480 format of the wide camera, YUV 420f. The luma
  plane goes to ORB-SLAM3 without conversion. Frame rate is fixed at 30 fps; video stabilisation and
  HDR are off because they warp the geometry. Exposure is capped (default 1/120 s) against motion
  blur, and focus is locked while mapping because focus breathing changes the focal length.
* **Intrinsics** come from the per-frame `CameraIntrinsicMatrix` attachment (falling back to the
  format's field of view), so no calibration file is needed. Lens distortion is assumed negligible
  for the wide camera.
* **IMU**: CoreMotion device motion at 100 Hz. Its acceleration (in g, with the opposite sign of a
  specific force) is converted to m/s². Camera and IMU timestamps share the host clock.
  The camera→IMU rotation follows from the sensor's landscape-right mounting:
  `x_c = −y_b, y_c = −x_b, z_c = −z_b` (`Capture/DeviceCalibration.swift`). The lever arm is
  set to zero, and the noise densities are inflated phone-grade values.
* **LiDAR**: `builtInLiDARDepthCamera` delivers float depth (e.g. 320×240) synchronised with
  the video. It is resized nearest-neighbour to the image size and used as ORB-SLAM3 RGB-D input.
  Points closer than 4 m count as "close" (trusted from a single frame).
* **Performance**: ORB-SLAM3 is always compiled with `-O3`/`NDEBUG`, even in Debug builds. Frames
  are dropped, not queued, when tracking falls behind, but IMU data is never dropped. Local Mapping
  runs at `USER_INITIATED` QoS and Loop Closing / global BA at `UTILITY`. The map view renders at
  30 fps and is fed by throttled snapshots. The vocabulary loads once per launch.

### Changes to ORB-SLAM3

The library sources are vendored in `ThirdParty/ORB_SLAM3`. The first commit is an unmodified
import of upstream `4452a3c`; the iOS changes are in a separate commit and listed in
[`IOS_CHANGES.md`](ThirdParty/ORB_SLAM3/IOS_CHANGES.md). In short: no Pangolin, Boost or OpenSSL,
exceptions instead of `exit()`, a clean shutdown, a shared binary vocabulary, thread QoS, clang/C++17
fixes, and a stack-use-after-scope fix in Local BA's Jacobian, found with AddressSanitizer.

## Testing without a phone

`Tools/HostTest` builds the same C++ for macOS and runs it on the TUM RGB-D fr1/xyz sequence,
including the Objective-C++ bridge with real `CVPixelBuffer`s:

```sh
brew install opencv cmake ninja
scripts/host_test.sh          # or ASAN=1 scripts/host_test.sh
```

On an M4 Pro: RGB-D (depth downsampled to the LiDAR's 320×240) tracks 798/798 frames with
1.3 cm keyframe ATE; monocular tracks 794/798 with 1.8 cm ATE after Sim(3) alignment. See
[`Tools/HostTest/README.md`](Tools/HostTest/README.md).

## Limitations

* No map save/load (ORB-SLAM3's Atlas serialisation needs Boost; not ported).
* Camera–IMU extrinsics and IMU noise are reasonable defaults, not calibrated values. For better
  Mono + IMU results, calibrate with [Kalibr](https://github.com/ethz-asl/kalibr) and update
  `DeviceCalibration.swift`.
* Long sessions use a lot of CPU and the phone gets warm. The HUD shows "hot!" when iOS reports
  serious thermal pressure.
* ORB-SLAM3 never frees culled keyframes or points while it runs, so memory grows during very
  long sessions. Everything is freed when you stop.

## Repository layout

```
project.yml                 XcodeGen project (ORBSLAM3 static library + ORB3iOS app)
iOS/ORB3iOS/App             app entry, settings, vocabulary loading
iOS/ORB3iOS/Capture         AVFoundation camera/LiDAR, CoreMotion IMU, device calibration
iOS/ORB3iOS/SLAM            SLAMEngine, Objective-C++ bridge, Metal map renderer
iOS/ORB3iOS/SLAM/Core       SlamSession: portable C++ facade over ORB_SLAM3::System
iOS/ORB3iOS/UI              SwiftUI screens, theme, Tosuto-chan
ThirdParty/ORB_SLAM3        ORB-SLAM3 library sources with iOS changes (GPL-3.0)
scripts/                    bootstrap, vocabulary converter, host test runner
Tools/HostTest              macOS build + dataset tests of the SLAM core
Tools/IconRenderer          renders the app icon from the SwiftUI mascot code
```

## License

Toast SLAM is free software, licensed under the **GNU General Public License v3.0**
([`LICENSE`](LICENSE)), because it includes and links ORB-SLAM3 (GPL-3.0). The project was
MIT-licensed before ORB-SLAM3 was integrated. It comes with **no warranty**.

Third-party components:

| Component | License | Where |
| --- | --- | --- |
| [ORB-SLAM3](https://github.com/UZ-SLAMLab/ORB_SLAM3), Campos, Elvira, Gómez Rodríguez, Montiel, Tardós (University of Zaragoza) | GPL-3.0 | `ThirdParty/ORB_SLAM3` |
| DBoW2 / DLib, Dorian Gálvez-López | BSD | `ThirdParty/ORB_SLAM3/Thirdparty/DBoW2` |
| g2o, Kümmerle et al. | BSD | `ThirdParty/ORB_SLAM3/Thirdparty/g2o` |
| Sophus, Hauke Strasdat | MIT | `ThirdParty/ORB_SLAM3/Thirdparty/Sophus` |
| [OpenCV](https://opencv.org) 4.14 | Apache-2.0 | downloaded to `Vendor/` |
| [Eigen](https://eigen.tuxfamily.org) 3.4 | MPL-2.0 | downloaded to `Vendor/` |

Tosuto-chan and the app artwork are original to this project and covered by the same license.
This project is not affiliated with or endorsed by the ORB-SLAM3 authors. If you use ORB-SLAM3 in
academic work, please cite:

> C. Campos, R. Elvira, J. J. Gómez Rodríguez, J. M. M. Montiel and J. D. Tardós,
> "ORB-SLAM3: An Accurate Open-Source Library for Visual, Visual-Inertial and Multi-Map SLAM",
> *IEEE Transactions on Robotics* 37(6):1874–1890, 2021.
