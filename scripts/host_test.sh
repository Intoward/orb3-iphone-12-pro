#!/bin/sh
# Builds the app's SLAM core for macOS and runs it on the TUM RGB-D "fr1/xyz" sequence.
# Needs: cmake, a C++17 compiler, OpenCV 4 (e.g. `brew install opencv cmake ninja`) and
# scripts/bootstrap.sh (for Eigen and ORBvoc.bin).
#
#   scripts/host_test.sh [sequence_dir]     # downloads fr1/xyz (~0.5 GB) if no dir is given
#   ASAN=1 scripts/host_test.sh             # AddressSanitizer build
#   CMAKE_ARGS="-DOpenCV_DIR=/path/to/lib/cmake/opencv4" scripts/host_test.sh
set -eu
cd "$(dirname "$0")/.."
ROOT=$(pwd)

[ -f iOS/ORB3iOS/Resources/ORBvoc.bin ] && [ -f Vendor/eigen/Eigen/Core ] || {
    echo "run scripts/bootstrap.sh first" >&2
    exit 1
}

SEQ=${1:-}
if [ -z "$SEQ" ]; then
    SEQ="$ROOT/Vendor/datasets/rgbd_dataset_freiburg1_xyz"
    if [ ! -d "$SEQ" ]; then
        mkdir -p "$ROOT/Vendor/datasets"
        echo "✦ downloading TUM RGB-D fr1/xyz"
        curl -fL -o "$ROOT/Vendor/datasets/fr1_xyz.tgz" \
            https://cvg.cit.tum.de/rgbd/dataset/freiburg1/rgbd_dataset_freiburg1_xyz.tgz
        tar -xzf "$ROOT/Vendor/datasets/fr1_xyz.tgz" -C "$ROOT/Vendor/datasets"
    fi
fi

BUILD="$ROOT/Tools/HostTest/build"
TYPE=Release
EXTRA=""
if [ "${ASAN:-0}" = "1" ]; then
    BUILD="$BUILD-asan"
    TYPE=RelWithDebInfo
    EXTRA="-DORB3_ASAN=ON"
    # container-overflow reports come from uninstrumented OpenCV code inlined into the test
    export ASAN_OPTIONS=detect_leaks=0:detect_container_overflow=0
fi

GEN=""
command -v ninja >/dev/null 2>&1 && GEN="-G Ninja"
# shellcheck disable=SC2086
cmake -S Tools/HostTest -B "$BUILD" $GEN -DCMAKE_BUILD_TYPE=$TYPE $EXTRA ${CMAKE_ARGS:-}
cmake --build "$BUILD" --parallel

cd "$BUILD"
VOC="$ROOT/iOS/ORB3iOS/Resources/ORBvoc.bin"
echo "✦ RGB-D (depth downsampled to 320x240 like the LiDAR), two sessions"
./orb3_tum "$VOC" "$SEQ" rgbd 100000 2
echo "✦ Monocular, two sessions"
./orb3_tum "$VOC" "$SEQ" mono 100000 2
if [ -x ./orb3_bridge_test ]; then
    echo "✦ Objective-C bridge with CVPixelBuffers"
    ./orb3_bridge_test "$VOC" "$SEQ" rgbd
fi
