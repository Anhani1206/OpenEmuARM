#!/usr/bin/env bash
# Build the official Azahar libretro core for OpenEmu's RetroArch bridge.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
AZAHAR_ROOT="${AZAHAR_ROOT:-/tmp/azahar-upstream}"
AZAHAR_BUILD_DIR="${AZAHAR_BUILD_DIR:-/tmp/openemu-azahar-libretro-arm64}"
CONFIGURATION="${CONFIGURATION:-Release}"
INSTALL_RETROARCH="${INSTALL_RETROARCH:-0}"

die() { echo "error: $*" >&2; exit 1; }
command -v cmake >/dev/null 2>&1 || die "cmake is required"
[[ "$(uname -s)" == "Darwin" ]] || die "Azahar builds require macOS"
[[ "$(uname -m)" == "arm64" ]] || die "Azahar builds require Apple Silicon"
if [[ ! -f "$AZAHAR_ROOT/CMakeLists.txt" ]]; then
    command -v git >/dev/null 2>&1 || die "git is required to fetch Azahar"
    rm -rf "$AZAHAR_ROOT"
    git clone --depth 1 https://github.com/Azahar-Emu/Azahar.git "$AZAHAR_ROOT"
fi

# The upstream clone is intentionally shallow, but its externals are git
# submodules and CMake's checks require them to be populated before configure.
git -c filter.lfs.process= -c filter.lfs.smudge=cat -c filter.lfs.required=false \
    -C "$AZAHAR_ROOT" submodule update --init --recursive

BUILD_JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"

cmake -S "$AZAHAR_ROOT" -B "$AZAHAR_BUILD_DIR" -G Ninja \
    -DCMAKE_BUILD_TYPE="$CONFIGURATION" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=13.4 \
    -DENABLE_QT=OFF -DENABLE_LIBRETRO=ON -DENABLE_TESTS=OFF \
    -DENABLE_OPENGL=ON -DENABLE_VULKAN=ON \
    -DUSE_SYSTEM_MOLTENVK=OFF -DENABLE_FFMPEG=OFF
cmake --build "$AZAHAR_BUILD_DIR" --target azahar_libretro -j"$BUILD_JOBS"

LIBRETRO_DYLIB="$AZAHAR_BUILD_DIR/bin/$CONFIGURATION/azahar_libretro.dylib"
[[ -f "$LIBRETRO_DYLIB" ]] || die "Azahar libretro core was not produced"
architectures="$(lipo -archs "$LIBRETRO_DYLIB")"
[[ "$architectures" == *arm64* ]] || die "Expected arm64 binary, got: $architectures"
echo "Built: $LIBRETRO_DYLIB"

if [[ "$INSTALL_RETROARCH" == "1" ]]; then
    CORES_DIR="$HOME/Library/Application Support/RetroArch/cores"
    INFO_DIR="$HOME/Library/Application Support/RetroArch/info"
    mkdir -p "$CORES_DIR" "$INFO_DIR"
    cp -f "$LIBRETRO_DYLIB" "$CORES_DIR/azahar_libretro.dylib"
    cp -f "$REPO_ROOT/Azahar/azahar_libretro.info" "$INFO_DIR/azahar_libretro.info"
    echo "Azahar installed in RetroArch's cores and info directories."
fi
