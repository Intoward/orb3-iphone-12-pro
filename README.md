<p align="center">
  <img src="docs/banner.png" width="100%" alt="Toast SLAM: ORB-SLAM3 live on the iPhone 12 Pro, with Tosuto-chan the kawaii French toast">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-17%2B-B8E1FF?style=for-the-badge&labelColor=5B3A29" alt="iOS 17+">
  <img src="https://img.shields.io/badge/device-iPhone%2012%20Pro-FFB5C8?style=for-the-badge&labelColor=5B3A29" alt="iPhone 12 Pro">
  <img src="https://img.shields.io/badge/engine-ORB--SLAM3-C9B8FF?style=for-the-badge&labelColor=5B3A29" alt="ORB-SLAM3">
  <img src="https://img.shields.io/badge/license-GPL--3.0-A8E6CF?style=for-the-badge&labelColor=5B3A29" alt="GPL-3.0">
  <img src="https://img.shields.io/badge/tested-on%20device%20%E2%9C%93-FFE08A?style=for-the-badge&labelColor=5B3A29" alt="Tested on device">
</p>

<p align="center">
  <b>Real-time visual(-inertial) SLAM on your phone</b>: the full ORB-SLAM3 running on the iPhone 12 Pro's<br>
  rear camera, IMU and LiDAR scanner, with <b>Tosuto-chan</b> (トーストちゃん), a slightly anxious slice of French toast, cheering you on.
</p>

<table align="center">
  <tr>
    <td align="center"><img src="docs/home.png" width="300" alt="Home screen: Tosuto-chan, the choose_flavor.exe window with the four SLAM modes, and the Start mapping button"></td>
    <td align="center"><img src="docs/map.png" width="300" alt="Map view: pastel point cloud coloured by height, butter-yellow keyframe trajectory and pink camera frustum on a midnight-purple grid"></td>
  </tr>
  <tr>
    <td align="center"><sub>home ✦ choose a flavor</sub></td>
    <td align="center"><sub>map ✦ points, trajectory & camera</sub></td>
  </tr>
</table>

<p align="center"><sub>Both images are rendered from the app's own SwiftUI and Metal code. The map is a real ORB-SLAM3 map of the TUM RGB-D <code>fr1/xyz</code> desk.</sub></p>

---

## ✦ Welcome <sub>ようこそ</sub>

Toast SLAM is a personal, non-commercial iOS app that runs
[ORB-SLAM3](https://github.com/UZ-SLAMLab/ORB_SLAM3) live on the iPhone and draws the map as it is
built. It is not on the App Store; you build it yourself with Xcode and run it on your own phone.

## ✦ Flavors <sub>モード</sub>

Four ORB-SLAM3 sensor configurations, matched to the iPhone 12 Pro's sensors:

| | Flavor | ORB-SLAM3 sensor | Sensors | Scale |
| :---: | --- | --- | --- | --- |
| 📷 | **Mono** <sub>たんがん</sub> | `MONOCULAR` | wide camera | arbitrary |
| 🌀 | **Mono + IMU** <sub>かんせい</sub> | `IMU_MONOCULAR` | wide camera + gyro/accelerometer | metric once the IMU is initialised |
| 📡 | **LiDAR** <sub>しんど</sub> | `RGBD` | wide camera + LiDAR depth | metric, starts instantly |
| ✨ | **LiDAR + IMU** <sub>ぜんぶ</sub> | `IMU_RGBD` | all three | metric |

> [!TIP]
> **LiDAR is the most robust flavor**, and the default. The camera-only flavors are fragile
> under quick motion; see [Known issues](#-known-issues-きをつけて).

## ✦ Features <sub>きのう</sub>

* 🎥 **Live camera view** with ORB keypoints: <b>mint</b> = matched to the map, <b>pink</b> = new.
* 🗺️ **Live 3D map in Metal**: points coloured by height, keyframe trajectory and current camera
  frustum. Drag to orbit, pinch to zoom, two-finger drag to pan, double-tap to recentre.
* 🔁 **Loop closing & map merging**, with a celebration from Tosuto-chan when they happen.
* 📦 **Export** the map (`.ply` point cloud), keyframe trajectory (TUM format) and session info.
  Files also appear in the Files app under *Toast SLAM › Exports*.
* 🍓 **Japanese Y2K / lo-fi UI**: strawberry-milk pastels, retro desktop windows, sticker shadows,
  sparkles and scanlines.

## ✦ Build & run <sub>つくりかた</sub>

**You need:** a Mac with **Xcode 16+** (Xcode 26 recommended), an **iPhone 12 Pro / Pro Max** on
**iOS 17+** with [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
on, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), Python 3, and an
Apple ID for signing. A free account works, but the app must then be reinstalled every 7 days. Other
LiDAR iPhones work too; iPhones without LiDAR get the two camera flavors.

```sh
git clone https://github.com/Intoward/orb3-iphone-12-pro.git
cd orb3-iphone-12-pro
scripts/bootstrap.sh      # OpenCV 4.14 iOS framework, Eigen 3.4, ORBvoc.bin (all checksum-pinned)
xcodegen generate
open ORB3iOS.xcodeproj
```

In Xcode, select the **ORB3iOS** target › *Signing & Capabilities* › your team (change the bundle
identifier if asked), pick your iPhone and press ⌘R. The app is device-only: the simulator has no
camera, and the prebuilt OpenCV framework has no arm64 simulator slice.

`bootstrap.sh` downloads ~120 MB into `Vendor/` (git-ignored) and converts ORB-SLAM3's 145 MB text
vocabulary into a 49 MB binary file that loads in well under a second.

## ✦ Using it <sub>つかいかた</sub>

1. **Pick a flavor** and tap **Start mapping** <sub>いただきます</sub>. The camera locks focus after
   about a second.
2. **Initialise:**
   * *LiDAR*: point at something textured within ~4 m.
   * *Mono*: slide the phone sideways ~20 cm, slowly.
   * *Mono + IMU*: the same, then keep moving gently (small figure-8s) until the HUD shows
     **IMU ✓ metric**.
3. **Map:** move smoothly, avoid blank walls, and revisit places so loops can close.
4. **Export** with the share button, **stop** with ✕, **reset** with ↺.

Tosuto-chan tells you how it's going:

<p align="center"><img src="docs/mascot-moods.png" width="680" alt="Tosuto-chan's moods: sleepy, curious, happy, worried, excited"></p>

| sleepy | curious | happy | worried | excited |
| :---: | :---: | :---: | :---: | :---: |
| loading / idle | initialising | tracking ✓ | lost (>_<) | loop closed, maps merged, IMU ready |

## ✦ Known issues <sub>きをつけて</sub>

### 🍞 Camera flavors often fail under quick motion

**Reported from device testing:** in the camera flavors (*Mono*, *Mono + IMU*), anything slightly
fast often ends the session. The LiDAR flavors hold up much better. This has not been diagnosed yet;
we don't yet know whether the app process crashes or tracking breaks down beyond recovery.
Several causes are plausible, and most look addressable:

* **The image itself:** at 30 fps a quick turn moves features further between frames than
  ORB-SLAM3's search windows expect, and fast motion adds blur and rolling-shutter skew. Monocular
  ORB-SLAM3 is known to be fragile here, and the A14's per-frame time budget leaves little slack.
  LiDAR depth avoids monocular re-initialisation, which is why those flavors cope better.
* **Recovery code paths:** after tracking is lost, ORB-SLAM3 resets the active map, starts a new
  map, tries to merge maps or re-initialises the IMU. These paths barely run in the desktop dataset
  tests, and upstream ORB-SLAM3 has open crash reports in them.
* **Our concurrency:** the map-snapshot thread calls `Atlas::GetCurrentMap()`, which can create a
  map while Tracking is resetting it at the same time. This is a race worth ruling out.

The iPhone 12 Pro's age is part of the story, but probably not all of it.

## ✦ Future work <sub>これから</sub>

* **Diagnose the fast-motion failures:** collect crash logs (*Settings › Privacy & Security ›
  Analytics & Improvements › Analytics Data › ToastSLAM-…*) or reproduce with Xcode attached to get a
  backtrace. Then replay fast sequences (TUM `fr1/360`, `fr1/desk2`, EuRoC `V1_03_difficult`) through
  `Tools/HostTest` with AddressSanitizer / ThreadSanitizer.
* **Harden the app side:** take map snapshots without touching `GetCurrentMap()` during resets (or
  between frames on the tracking queue), and auto-reset cleanly after prolonged loss instead of
  getting stuck.
* **Make fast motion easier to track:** 60 fps capture, the 1/250 s shutter limit by default, more
  ORB features / lower FAST thresholds for the camera flavors, and an IMU (or ARKit) motion prior
  during fast turns.
* **Calibrate** camera–IMU extrinsics and IMU noise with [Kalibr](https://github.com/ethz-asl/kalibr)
  instead of defaults.
* **Map save/load** (needs a Boost-free Atlas serialiser).

## ✦ How it works <sub>しくみ</sub>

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

<details>
<summary><b>iPhone 12 Pro specifics</b></summary>

* **Camera**: the 4:3 full-field-of-view 640×480 format of the wide camera, YUV 420f. The luma
  plane goes to ORB-SLAM3 without conversion. Frame rate is fixed at 30 fps; video stabilisation and
  HDR are off because they warp the geometry. Exposure is capped (default 1/120 s) against motion
  blur, and focus is locked while mapping because focus breathing changes the focal length.
* **Intrinsics** come from the per-frame `CameraIntrinsicMatrix` attachment (falling back to the
  format's field of view), so no calibration file is needed. Lens distortion is assumed negligible
  for the wide camera.
* **IMU**: CoreMotion device motion at 100 Hz. Its acceleration (in g, with the opposite sign of a
  specific force) is converted to m/s², and camera and IMU timestamps share the host clock. The
  camera→IMU rotation follows from the sensor's landscape-right mounting:
  `x_c = −y_b, y_c = −x_b, z_c = −z_b` (`Capture/DeviceCalibration.swift`). The lever arm is zero,
  and the noise densities are inflated phone-grade values.
* **LiDAR**: `builtInLiDARDepthCamera` delivers float depth (e.g. 320×240) synchronised with the
  video. It is resized nearest-neighbour to the image size and used as ORB-SLAM3 RGB-D input. Points
  closer than 4 m count as "close" (trusted from a single frame).
* **Performance**: ORB-SLAM3 is always compiled with `-O3`/`NDEBUG`, even in Debug builds. Frames
  are dropped, not queued, when tracking falls behind, but IMU data is never dropped. Local Mapping
  runs at `USER_INITIATED` QoS and Loop Closing / global BA at `UTILITY`. The map view renders at
  30 fps and is fed by throttled snapshots. The vocabulary loads once per launch.

</details>

<details>
<summary><b>Changes to ORB-SLAM3</b></summary>

The library sources are vendored in `ThirdParty/ORB_SLAM3`. The first commit is an unmodified import
of upstream `4452a3c`; the iOS changes are in a separate commit and listed in
[`IOS_CHANGES.md`](ThirdParty/ORB_SLAM3/IOS_CHANGES.md). In short: no Pangolin, Boost or OpenSSL,
exceptions instead of `exit()`, a clean shutdown, a shared binary vocabulary, thread QoS,
clang/C++17 fixes, and a stack-use-after-scope fix in Local BA's Jacobian, found with
AddressSanitizer.

</details>

## ✦ Testing without a phone <sub>パソコンでテスト</sub>

`Tools/HostTest` builds the same C++ for macOS and runs it on the TUM RGB-D `fr1/xyz` sequence,
including the Objective-C++ bridge with real `CVPixelBuffer`s:

```sh
brew install opencv cmake ninja
scripts/host_test.sh          # or ASAN=1 scripts/host_test.sh
```

| Mode (M4 Pro, 798 frames) | Tracked | Keyframe ATE |
| --- | :---: | :---: |
| RGB-D (depth downsampled to the LiDAR's 320×240) | 798 / 798 | 1.3 cm |
| Monocular (after Sim(3) alignment) | 794 / 798 | 1.8 cm |

`fr1/xyz` is a slow, gentle sequence, so it does not cover the fast-motion issue above. See
[`Tools/HostTest/README.md`](Tools/HostTest/README.md).

## ✦ Limitations <sub>できないこと</sub>

* No map save/load (ORB-SLAM3's Atlas serialisation needs Boost; not ported).
* Camera–IMU extrinsics and IMU noise are reasonable defaults, not calibrated values.
* Long sessions use a lot of CPU and the phone gets warm. The HUD shows "hot!" when iOS reports
  serious thermal pressure.
* ORB-SLAM3 never frees culled keyframes or points while it runs, so memory grows during very long
  sessions. Everything is freed when you stop.

## ✦ Repository layout <sub>なかみ</sub>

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
Tools/IconRenderer          renders the app icon, mascot sheet and README banner from SwiftUI
docs/                       README images
```

## ✦ License <sub>ライセンス</sub>

Toast SLAM is free software, licensed under the **GNU General Public License v3.0**
([`LICENSE`](LICENSE)), because it includes and links ORB-SLAM3 (GPL-3.0). The project was
MIT-licensed before ORB-SLAM3 was integrated. It comes with **no warranty**.

| Component | License | Where |
| --- | --- | --- |
| [ORB-SLAM3](https://github.com/UZ-SLAMLab/ORB_SLAM3), Campos, Elvira, Gómez Rodríguez, Montiel, Tardós (University of Zaragoza) | GPL-3.0 | `ThirdParty/ORB_SLAM3` |
| DBoW2 / DLib, Dorian Gálvez-López | BSD | `ThirdParty/ORB_SLAM3/Thirdparty/DBoW2` |
| g2o, Kümmerle et al. | BSD | `ThirdParty/ORB_SLAM3/Thirdparty/g2o` |
| Sophus, Hauke Strasdat | MIT | `ThirdParty/ORB_SLAM3/Thirdparty/Sophus` |
| [OpenCV](https://opencv.org) 4.14 | Apache-2.0 | downloaded to `Vendor/` |
| [Eigen](https://eigen.tuxfamily.org) 3.4 | MPL-2.0 | downloaded to `Vendor/` |

Tosuto-chan and the app artwork are original to this project and covered by the same license. This
project is not affiliated with or endorsed by the ORB-SLAM3 authors. If you use ORB-SLAM3 in
academic work, please cite:

> C. Campos, R. Elvira, J. J. Gómez Rodríguez, J. M. M. Montiel and J. D. Tardós,
> "ORB-SLAM3: An Accurate Open-Source Library for Visual, Visual-Inertial and Multi-Map SLAM",
> *IEEE Transactions on Robotics* 37(6):1874–1890, 2021.

<p align="center">
  <img src="docs/app-icon.png" width="72" alt="Toast SLAM icon"><br>
  <sub>made with butter, syrup & bundle adjustment ✦ (´｡• ᵕ •｡`)</sub>
</p>
