# ORB3 for iPhone 12 Pro

This repository contains the upstream [ORB-SLAM3](https://github.com/UZ-SLAMLab/ORB_SLAM3) source as a Git submodule and an XcodeGen-based iOS camera app scaffold.

## Set up the iOS app

Requirements: macOS, Xcode 15 or later, XcodeGen, and an iPhone 12 Pro running iOS 15 or later. To check out the upstream source and generate the Xcode project:

```sh
git clone --recurse-submodules https://github.com/Intoward/orb3-iphone-12-pro.git
cd orb3-iphone-12-pro
brew install xcodegen
xcodegen generate
open ORB3iOS.xcodeproj
```

In Xcode, select the `ORB3iOS` scheme, set your development team under Signing & Capabilities, select the connected iPhone 12 Pro, and run. The app requests camera access and displays a live rear-camera preview. Camera frames are exposed through `CameraModel.onFrame` for the native SLAM adapter.

## Current integration boundary

The app is currently a camera and Xcode host scaffold; **it does not yet run ORB-SLAM3**. The upstream project’s documented build is a desktop/Linux build: it expects Pangolin for visualization, OpenCV, Eigen, and desktop-oriented build settings. The iOS app target does not compile or link those sources. Running SLAM on-device still requires an iOS-compatible build of the ORB-SLAM3 core and its dependencies, a camera-frame adapter, vocabulary and camera calibration assets, and (for visual-inertial mode) a Core Motion adapter and sensor calibration. The iPhone 12 Pro’s LiDAR is not used by this monocular camera scaffold.

Upstream ORB-SLAM3 is licensed under GPL-3.0; review its license and the licenses of its dependencies before distributing an app that links it.

## Repository layout

- `ORB_SLAM3/` — upstream ORB-SLAM3 Git submodule, pinned to a specific upstream revision.
- `project.yml` — XcodeGen project definition.
- `iOS/ORB3iOS/` — SwiftUI app host, camera preview, and camera frame callback.
