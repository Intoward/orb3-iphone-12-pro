#!/bin/sh
# Fetches the build dependencies that are not stored in git and prepares the vocabulary:
#   Vendor/opencv2.framework   OpenCV iOS framework (prebuilt release, thinned to arm64)
#   Vendor/eigen               Eigen headers
#   iOS/ORB3iOS/Resources/ORBvoc.bin   ORB-SLAM3 vocabulary in the fast binary format
#
# Every download is pinned and verified with SHA-256. Re-running is cheap: downloads are cached
# in Vendor/downloads and finished steps are skipped (pass --force to redo them).
set -eu

cd "$(dirname "$0")/.."
ROOT=$(pwd)

OPENCV_VERSION=4.14.0
OPENCV_URL="https://github.com/opencv/opencv/releases/download/${OPENCV_VERSION}/opencv-${OPENCV_VERSION}-ios-framework.zip"
OPENCV_SHA256=f4f428fa9270adf95b3ed4705eb18ba3028ed2c2777a4f1a002739b869986a6a

EIGEN_VERSION=3.4.0
EIGEN_URL="https://gitlab.com/libeigen/eigen/-/archive/${EIGEN_VERSION}/eigen-${EIGEN_VERSION}.tar.gz"
EIGEN_SHA256=8586084f71f9bde545ee7fa6d00288b264a2b7ac3607b974e54d13e7162c1c72

# Same upstream commit as the vendored sources in ThirdParty/ORB_SLAM3.
ORBSLAM3_COMMIT=4452a3c4ab75b1cde34e5505a36ec3f9edcdc4c4
VOCAB_URL="https://raw.githubusercontent.com/UZ-SLAMLab/ORB_SLAM3/${ORBSLAM3_COMMIT}/Vocabulary/ORBvoc.txt.tar.gz"
VOCAB_SHA256=ff2d0e82a69a8f4c5c002e3a0dff82a00e5872e1659fac1b996f41166b92693b

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

VENDOR="$ROOT/Vendor"
CACHE="$VENDOR/downloads"
VOCAB_BIN="$ROOT/iOS/ORB3iOS/Resources/ORBvoc.bin"
mkdir -p "$CACHE" "$(dirname "$VOCAB_BIN")"

if [ -t 1 ]; then
    say() { printf '\033[1;35m✦ %s\033[0m\n' "$*"; }
else
    say() { printf '✦ %s\n' "$*"; }
fi

fetch() { # url file sha256
    if [ -f "$2" ] && [ "$(shasum -a 256 "$2" | cut -d' ' -f1)" = "$3" ]; then
        return
    fi
    say "downloading $(basename "$2")"
    curl -fL --retry 3 -o "$2.part" "$1"
    actual=$(shasum -a 256 "$2.part" | cut -d' ' -f1)
    if [ "$actual" != "$3" ]; then
        rm -f "$2.part"
        echo "error: checksum mismatch for $1" >&2
        echo "  expected $3" >&2
        echo "  got      $actual" >&2
        exit 1
    fi
    mv "$2.part" "$2"
}

# --- OpenCV -----------------------------------------------------------------
if [ $FORCE -eq 1 ] || [ ! -d "$VENDOR/opencv2.framework" ]; then
    fetch "$OPENCV_URL" "$CACHE/opencv-${OPENCV_VERSION}-ios-framework.zip" "$OPENCV_SHA256"
    say "unpacking OpenCV ${OPENCV_VERSION}"
    rm -rf "$VENDOR/opencv2.framework" "$CACHE/opencv-unzip"
    mkdir -p "$CACHE/opencv-unzip"
    unzip -q "$CACHE/opencv-${OPENCV_VERSION}-ios-framework.zip" -d "$CACHE/opencv-unzip"
    mv "$CACHE/opencv-unzip/opencv2.framework" "$VENDOR/opencv2.framework"
    rm -rf "$CACHE/opencv-unzip"
    # Keep only the device slice: ~4x smaller and faster to link.
    BIN="$VENDOR/opencv2.framework/Versions/A/opencv2"
    if lipo -info "$BIN" | grep -q "arm64" && lipo -info "$BIN" | grep -q "Architectures in the fat file"; then
        lipo "$BIN" -thin arm64 -output "$BIN.arm64"
        mv "$BIN.arm64" "$BIN"
    fi
else
    say "OpenCV already in Vendor/ (use --force to refresh)"
fi

# --- Eigen ------------------------------------------------------------------
if [ $FORCE -eq 1 ] || [ ! -f "$VENDOR/eigen/Eigen/Core" ]; then
    fetch "$EIGEN_URL" "$CACHE/eigen-${EIGEN_VERSION}.tar.gz" "$EIGEN_SHA256"
    say "unpacking Eigen ${EIGEN_VERSION}"
    rm -rf "$VENDOR/eigen"
    mkdir -p "$VENDOR/eigen"
    tar -xzf "$CACHE/eigen-${EIGEN_VERSION}.tar.gz" -C "$VENDOR/eigen" --strip-components 1
else
    say "Eigen already in Vendor/ (use --force to refresh)"
fi

# --- ORB vocabulary ---------------------------------------------------------
if [ $FORCE -eq 1 ] || [ ! -f "$VOCAB_BIN" ]; then
    fetch "$VOCAB_URL" "$CACHE/ORBvoc.txt.tar.gz" "$VOCAB_SHA256"
    say "converting ORBvoc.txt to the binary format (takes a few seconds)"
    TMP=$(mktemp -d)
    tar -xzf "$CACHE/ORBvoc.txt.tar.gz" -C "$TMP"
    python3 -I "$ROOT/scripts/convert_vocabulary.py" "$TMP/ORBvoc.txt" "$VOCAB_BIN"
    rm -rf "$TMP"
else
    say "ORBvoc.bin already exists (use --force to rebuild)"
fi

say "done! next:"
echo "    brew install xcodegen   # if you don't have it yet"
echo "    xcodegen generate && open ORB3iOS.xcodeproj"
