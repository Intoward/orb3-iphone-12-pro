# ORB-SLAM3 — modifications for the iOS port

This directory contains the library sources of [ORB-SLAM3](https://github.com/UZ-SLAMLab/ORB_SLAM3)
(commit `4452a3c4ab75b1cde34e5505a36ec3f9edcdc4c4`, February 2022): `include/`, `src/` and the
bundled `Thirdparty/` code (DBoW2, g2o, Sophus). ORB-SLAM3 is free software under the GNU GPL v3
(see `LICENSE`). Examples, evaluation scripts, datasets and the vocabulary are not included; the
vocabulary is downloaded by `scripts/bootstrap.sh`.

Following section 5(a) of the GPL, this file lists the changes made for the iOS port (2026). The
unmodified upstream import is a separate git commit ("Vendor upstream ORB-SLAM3 sources"), so
`git diff <that commit> -- ThirdParty/ORB_SLAM3` shows every change line by line. Modified files
are also marked with `[iOS port]` comments.

## Build portability (Apple clang / libc++ / C++17)

* g2o: `std::tr1::unordered_map` / `std::tr1::shared_ptr` → `std::unordered_map` / `std::shared_ptr`;
  `#include <eigen3/Eigen/...>` → `#include <Eigen/...>`; pre-generated `Thirdparty/g2o/config.h`.
* `ORBmatcher.cc`, `DBoW2/FORB.cpp`: `<stdint-gcc.h>` → `<stdint.h>`.
* `ORBextractor.cc`, `FrameDrawer.cc`: dropped the unused `opencv2/highgui` include.
* `LoopClosing.h`: `mnFullBAIdx` was a `bool` that the code increments; it is now an `int`
  (incrementing a `bool` is ill-formed in C++17).

## Removed desktop-only dependencies

* **Pangolin**: `src/Viewer.cc` removed; `include/Viewer.h` is a no-op stub (System never creates a
  viewer). `MapDrawer` keeps only the thread-safe "current camera pose" used by Tracking, plus a
  getter. The app renders the map itself with Metal. `Map.h` no longer includes Pangolin
  (`GLubyte*` → `unsigned char*`).
* **Boost.Serialization / OpenSSL**: all `serialize()` methods and `SerializationUtils.h` removed,
  as were `System::SaveAtlas/LoadAtlas/CalculateCheckSum`. Atlas (map) save/load is therefore not
  available; `System.LoadAtlasFromFile` / `System.SaveAtlasToFile` are ignored with a warning.

## Behaviour changes for running inside an app

* `System` and `Settings` throw `std::runtime_error` / `std::logic_error` instead of calling
  `exit()` on bad settings, a missing vocabulary or a wrong `Track*` call.
* `System(ORBVocabulary*, settingsFile, sensor)` constructor: reuses an already-loaded vocabulary
  (not owned by `System`), so the app loads it once per launch. `System::LoadVocabulary()` loads
  `*.bin` files with the new binary loader and anything else as `ORBvoc.txt`.
* `System::~System()` (new): stops global BA, Loop Closing and Local Mapping in a deadlock-free
  order, joins the threads and deletes the KeyFrames/MapPoints still referenced by the Atlas, so
  sessions can be started and stopped repeatedly. `TrackStereo`/`TrackRGBD` return immediately
  after shutdown, as `TrackMonocular` already did.
* `LoopClosing::StopGlobalBundleAdjustment()` (new) aborts and joins a running global BA. The
  detached-thread pointer is now reset to `NULL` after `delete` (it was left dangling), and
  Loop Closing's waits for Local Mapping to pause also end if Local Mapping has finished.
* `Frame::mbInitialComputations` is reset when a `System` is created, so a new session with a
  different resolution/calibration recomputes the static image-grid parameters.
* Accessors for the app: `System::GetAtlas()`, `GetCurrentCameraPose()`, `IsImuInitialized()`,
  `GetSensor()`, `GetNumLoopClosures()`, `GetNumMapMerges()` (atomic counters in LoopClosing).
* Thread names and QoS classes on Apple platforms: Local Mapping runs at `USER_INITIATED`, Loop
  Closing and global BA at `UTILITY`, so the scheduler favours tracking and mapping on the A14's
  performance cores.

## Vocabulary

* `TemplatedVocabulary::loadFromBinaryFile()` / `saveToBinaryFile()` (new): a flat little-endian
  format (`ORBVOCB1`) that loads in ~80 ms on an M4 Pro vs ~3.6 s for `ORBvoc.txt`.
  `scripts/convert_vocabulary.py` writes the same format. The text loader turns the trailing
  newline of `ORBvoc.txt` into one bogus extra word; the converter skips it, and otherwise the
  vocabularies produce identical bag-of-words vectors (`Tools/HostTest` `orb3_vocab compare`).

## Bug fix found with AddressSanitizer

* `OptimizableTypes.cpp`, `EdgeSE3ProjectXYZ::linearizeOplus()`: `auto projectJac =
  -pCamera->projectJac(...)` stored an Eigen expression that referenced a destroyed temporary
  (stack-use-after-scope), so Local BA could read garbage Jacobians. It now stores an
  `Eigen::Matrix<double,2,3>`.

## Licences of bundled third-party code

* DBoW2 / DLib: BSD (`Thirdparty/DBoW2/LICENSE.txt`, added here; upstream ORB-SLAM3 omitted it).
* g2o: BSD (`Thirdparty/g2o/license-bsd.txt`).
* Sophus: MIT (`Thirdparty/Sophus/LICENSE.txt`).
* See `Dependencies.md` for code derived from OpenCV, EPnP and MLPnP inside `src/`.
