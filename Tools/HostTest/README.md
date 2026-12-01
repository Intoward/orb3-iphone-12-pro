# Host tests

These tools compile the exact C++ that ships in the app (vendored ORB-SLAM3 + `SlamSession` +
the Objective-C++ bridge) for macOS, so SLAM can be checked on public datasets without a phone.

| Target | What it does |
| --- | --- |
| `orb3_tum` | Runs `SlamSession` on a [TUM RGB-D](https://cvg.cit.tum.de/data/datasets/rgbd-dataset) sequence (monocular or RGB-D with depth downsampled to the LiDAR's 320×240), exports PLY + TUM trajectory, prints the keyframe ATE against ground truth, and destroys/recreates the session to test teardown. |
| `orb3_bridge_test` | Drives `ORBSlamBridge` with real `CVPixelBuffer`s (420f luma + DepthFloat32), the same way the app does. |
| `orb3_vocab` | `convert` ORBvoc.txt → binary, or `compare` two vocabularies (load time + identical BoW output). |
| `render_map/` | Renders an exported map with the app's Metal `MapRenderer` into a PNG. |

```sh
brew install opencv cmake ninja
scripts/bootstrap.sh
scripts/host_test.sh            # downloads TUM fr1/xyz on first run
ASAN=1 scripts/host_test.sh     # AddressSanitizer build
```

Results on an M4 Pro (fr1/xyz, 798 frames, 1000 ORB features). ATE is the keyframe RMSE after
SE(3) alignment (RGB-D) or Sim(3) alignment (monocular):

| Mode | Frames tracked | Keyframe ATE | Mean tracking time |
| --- | --- | --- | --- |
| RGB-D (depth at 320×240) | 798 / 798 | 1.2–1.3 cm | 7.5 ms |
| Monocular | 794 / 798 | 1.8–1.9 cm | 7 ms |

These are desktop numbers; the A14 in the iPhone 12 Pro is slower, so expect tracking to take
several times longer on the phone (not yet measured on a device).
