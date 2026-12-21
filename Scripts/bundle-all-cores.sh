#!/usr/bin/env bash
# Build and embed every native OpenEmu core in a Release app.
# This creates a local validation app; notarization is handled separately.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"

die() { echo "error: $*" >&2; exit 1; }

[ "$#" -ge 1 ] && [ "$#" -le 2 ] || die "usage: $0 /path/to/OpenEmu.xcarchive [output-app]"

ARCHIVE="$1"
SOURCE_APP="$ARCHIVE/Products/Applications/OpenEmu.app"
OUTPUT_APP="${2:-$(dirname "$ARCHIVE")/OpenEmu-with-all-cores.app}"
APP="$OUTPUT_APP"
PLUGINS="$APP/Contents/PlugIns/Cores"
BRIDGE="$APP/Contents/PlugIns/OpenEmuLibretroBridge.oecoreplugin/Contents/MacOS/OpenEmuLibretroBridge"
DERIVED_ROOT="${CORE_DERIVED_DATA_ROOT:-/tmp/OpenEmu-All-Cores-DD}"
# The three bundled Arcade RetroArch cores are prebuilt distribution plugins.
# Keep them outside the source tree and point this variable at an app that
# contains the known-good bundles from the previous release.
ARCADE_RETROARCH_SOURCE_APP="${ARCADE_RETROARCH_SOURCE_APP:-/tmp/openemu-release/OpenEmuARM.app}"
# Optional direct source for the installed RetroArch bundles. This is useful
# when the previous release app is unavailable but the tested cores already
# exist in Application Support.
ARCADE_RETROARCH_CORES_DIR="${ARCADE_RETROARCH_CORES_DIR:-}"
# Optional directory containing release bundles for the cores updated for
# OpenEmuARM 2.2.0. When set, only these named bundles are replaced in the
# assembled app; every other core continues to come from the local build.
UPDATED_CORE_BUNDLE_DIR="${UPDATED_CORE_BUNDLE_DIR:-}"

[ -d "$ARCHIVE" ] || die "archive not found: $ARCHIVE"
[ -d "$SOURCE_APP" ] || die "OpenEmu.app not found in archive: $SOURCE_APP"

rm -rf "$OUTPUT_APP"
ditto "$SOURCE_APP" "$OUTPUT_APP"
[ -x "$BRIDGE" ] || die "OpenEmu libretro bridge not found in archive"
mkdir -p "$PLUGINS" "$DERIVED_ROOT"

echo "building: Opera"
SRCROOT="$REPO_ROOT/OpenEmu" \
TARGET_BUILD_DIR="$(dirname "$APP")" \
WRAPPER_NAME="$(basename "$APP")" \
DERIVED_FILES_DIR="$DERIVED_ROOT/Opera" \
BUILT_PRODUCTS_DIR="$APP/Contents/PlugIns" \
    "$SCRIPT_DIR/build-opera-bundled.sh"
[ -d "$PLUGINS/Opera-RetroArch.oecoreplugin" ] || die "Opera core was not produced"

stage_core() {
    local source="$1"
    local name="$2"
    local destination="$PLUGINS/$name.oecoreplugin"
    [ -d "$source" ] || die "core was not produced: $source"
    rm -rf "$destination"
    ditto "$source" "$destination"
    stamp_core "$destination"
    codesign --force --deep --sign - "$destination"
    codesign --verify --deep --strict "$destination" || die "codesign failed: $name"
    echo "staged: $name"
}

stage_prebuilt_core() {
    local source="$1"
    local destination="$PLUGINS/$(basename "$source")"
    [ -d "$source" ] || die "prebuilt core was not found: $source"
    rm -rf "$destination"
    ditto "$source" "$destination"
    stamp_core "$destination"
    codesign --force --deep --sign - "$destination"
    codesign --verify --deep --strict "$destination" || die "codesign failed: $(basename "$source")"
    echo "staged: $(basename "$source")"
}

stage_arcade_retroarch_cores() {
    local source_root fallback_root
    if [ -n "$ARCADE_RETROARCH_CORES_DIR" ]; then
        source_root="$ARCADE_RETROARCH_CORES_DIR"
    else
        source_root="$ARCADE_RETROARCH_SOURCE_APP/Contents/PlugIns/Cores"
    fi
    fallback_root="$ARCADE_RETROARCH_SOURCE_APP/Contents/PlugIns/Cores"
    [ -d "$source_root" ] || die "Arcade RetroArch source cores not found: $source_root"

    stage_arcade_core() {
        local name="$1" source="$source_root/$1"
        # Installed RetroArch entries can be metadata-only stubs. Prefer the
        # known-good release bundle when the selected source has no dylib.
        if ! find "$source/Contents" -type f -name '*.dylib' -print -quit 2>/dev/null | grep -q .; then
            source="$fallback_root/$name"
        fi
        stage_prebuilt_core "$source"
    }

    stage_arcade_core "MAME 2003 (0.78)-RetroArch.oecoreplugin"
    stage_arcade_core "MAME 2003-Plus-RetroArch.oecoreplugin"
    stage_arcade_core "MAME 2010 (0.139)-RetroArch.oecoreplugin"
    stage_arcade_core "FinalBurn Neo-RetroArch.oecoreplugin"
}

stage_updated_core() {
    local name="$1"
    local zip="$UPDATED_CORE_BUNDLE_DIR/$name.oecoreplugin.zip"
    local unpacked="$DERIVED_ROOT/updated-$name"
    [ -f "$zip" ] || die "updated core bundle was not found: $zip"
    rm -rf "$unpacked"
    mkdir -p "$unpacked"
    unzip -q "$zip" -d "$unpacked"
    stage_prebuilt_core "$unpacked/$name.oecoreplugin"
}

stamp_core() {
    local plist="$1/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Delete :OEBundledCoreRefreshRevision" "$plist" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :OEBundledCoreRefreshRevision string 20261201.1" "$plist"
}

OPENEMU_SDK_DERIVED_DATA="${OPENEMU_SDK_DERIVED_DATA:-$DERIVED_ROOT/OpenEmu-SDK}"
xcodebuild -project "$REPO_ROOT/OpenEmu-SDK/OpenEmu-SDK.xcodeproj" \
    -scheme OpenEmuBase -configuration Release \
    -derivedDataPath "$OPENEMU_SDK_DERIVED_DATA" \
    -destination 'platform=macOS,arch=arm64' \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build

SDK_PRODUCTS="$OPENEMU_SDK_DERIVED_DATA/Build/Products/Release"
[ -d "$SDK_PRODUCTS/OpenEmuBase.framework" ] || die "OpenEmuBase framework was not produced"

stage_xcode_core() {
    local project="$1" scheme="$2" bundle="$3"
    local dd="$DERIVED_ROOT/$bundle"
    local source="$dd/Build/Products/Release/$bundle.oecoreplugin"
    local project_path="$REPO_ROOT/$project"
    if [[ "$project_path" != *.xcodeproj ]]; then
        project_path="$project_path/$scheme.xcodeproj"
    fi
    [ -d "$project_path" ] || die "project not found: $project_path"
    local build_args=("FRAMEWORK_SEARCH_PATHS=$SDK_PRODUCTS")
    if [ "$bundle" = "4DO" ]; then
        build_args+=("HEADER_SEARCH_PATHS=$REPO_ROOT/OpenEmu-SDK")
    elif [ "$bundle" = "PPSSPP" ]; then
        build_args+=(
            "MACOSX_DEPLOYMENT_TARGET=12.0"
            "EXCLUDED_SOURCE_FILE_NAMES=gl3stub.c"
        )
    elif [ "$bundle" = "Dolphin" ]; then
        # Xcode 26 no longer accepts Dolphin's upstream 11.5 deployment target.
        build_args+=("MACOSX_DEPLOYMENT_TARGET=12.0")
    elif [ "$bundle" = "Mupen64Plus" ]; then
        build_args+=("HEADER_SEARCH_PATHS=$REPO_ROOT/OpenEmu-SDK $REPO_ROOT/OpenEmuKit/Source $REPO_ROOT/Vendor/rcheevos/include $REPO_ROOT/Mupen64Plus/GLideN64/src $REPO_ROOT/Mupen64Plus/GLideN64/src/inc $REPO_ROOT/Mupen64Plus/GLideN64/src/osal $REPO_ROOT/Mupen64Plus/GLideN64/src/xxHash $REPO_ROOT/Mupen64Plus/mupen64plus-core/src $REPO_ROOT/Mupen64Plus/mupen64plus-core/subprojects/md5 $REPO_ROOT/Mupen64Plus/mupen64plus-core/subprojects/minizip $REPO_ROOT/Mupen64Plus/mupen64plus-core/subprojects/xxhash $REPO_ROOT/Mupen64Plus/angrylion-rdp-plus/src $REPO_ROOT/Mupen64Plus/angrylion-rdp-plus/src/plugin/mupen64plus $REPO_ROOT/Mupen64Plus/Compatibility $REPO_ROOT/Mupen64Plus/Compatibility/SDL")
    elif [ "$bundle" = "VecXGL" ]; then
        build_args+=("HEADER_SEARCH_PATHS=$REPO_ROOT/OpenEmu-SDK $REPO_ROOT/OpenEmuKit/Source")
    fi
    # Some core projects reference the shared RetroAchievements bridge from
    # source without listing its implementation in their target.  The release
    # packager can supply a force-loaded bridge archive without editing those
    # projects or their generated project files.
    if [ -n "${CORE_OTHER_LDFLAGS:-}" ] && [[ "$bundle" =~ ^(Dolphin|Flycast|Bliss|JollyCV|VirtualJaguar)$ ]]; then
        # The caller supplies the target's existing system libraries together
        # with the force-load flag; this keeps the injection compatible with
        # projects that define their own OTHER_LDFLAGS.
        build_args+=("OTHER_LDFLAGS=${CORE_OTHER_LDFLAGS}")
    fi
    xcodebuild -project "$project_path" -scheme "$scheme" -configuration Release \
        -derivedDataPath "$dd" -destination 'platform=macOS,arch=arm64' \
        ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
        "${build_args[@]}" build
    stage_core "$source" "$bundle"
}

stage_pokemini_system_plugin() {
    local source="$REPO_ROOT/OpenEmu/SystemPlugins/Pokemon mini"
    local bundle="$APP/Contents/PlugIns/Systems/Pokemon mini.oesystemplugin"
    local resources="$bundle/Contents/Resources"
    local executable="$bundle/Contents/MacOS/Pokemon mini"
    local plist="$bundle/Contents/Info.plist"
    local asset_plist="$DERIVED_ROOT/PokemonMini-assets.plist"
    local prebuilt="$ARCADE_RETROARCH_SOURCE_APP/Contents/PlugIns/Systems/Pokemon mini.oesystemplugin"

    # Reuse the known-good complete system plugin when available. This avoids
    # making the final distribution depend on actool's host-only module cache.
    if [ -d "$prebuilt" ]; then
        rm -rf "$bundle"
        ditto "$prebuilt" "$bundle"
        codesign --force --deep --sign - "$bundle"
        codesign --verify --deep --strict "$bundle" || die "codesign failed: Pokemon mini system plugin"
        echo "staged system plugin: Pokemon mini (prebuilt)"
        return
    fi

    [ -d "$source" ] || die "PokeMini system plugin source was not found: $source"
    rm -rf "$bundle"
    mkdir -p "$resources" "$(dirname "$executable")"

    clang -bundle -fobjc-arc -fmodules \
        -arch arm64 -mmacosx-version-min=11.0 \
        -F"$APP/Contents/Frameworks" \
        -I"$REPO_ROOT/OpenEmu-SDK" -I"$REPO_ROOT/OpenEmu-SDK/OpenEmuSystem" -I"$source" \
        "$source/OEPMSystemResponder.m" \
        -framework OpenEmuSystem -framework Cocoa \
        -o "$executable"

    cp "$source/Keyboard-Mappings.plist" "$resources/"
    cp "$source/Controller-Mappings.plist" "$resources/"
    cp "$source/Controller-Preferences.plist" "$resources/"
    local actool_cache="$DERIVED_ROOT/PokeMini-actool-module-cache"
    mkdir -p "$actool_cache"
    CLANG_MODULE_CACHE_PATH="$actool_cache" xcrun actool "$source/Images.xcassets" --compile "$resources" \
        --platform macosx --minimum-deployment-target 11.0 \
        --output-partial-info-plist "$asset_plist" >/dev/null

    cp "$source/Pokemon mini-Info.plist" "$plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable Pokemon mini" "$plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier org.openemu.PokemonMini" "$plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName Pokemon mini" "$plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundlePackageType BNDL" "$plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDevelopmentRegion en" "$plist"
    /usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms array" "$plist" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms:0 string MacOSX" "$plist"

    codesign --force --deep --sign - "$bundle"
    codesign --verify --deep --strict "$bundle" || die "codesign failed: Pokemon mini system plugin"
    echo "staged system plugin: Pokemon mini"
}

stage_xcode_core "4DO" "4DO" "4DO"
stage_xcode_core "Mupen64Plus" "Mupen64Plus" "Mupen64Plus"

CORE_SPECS=(
  "MAME|MAME|MAME"
  "Stella|Stella|Stella"
  "Atari800|Atari800|Atari800"
  "ProSystem|ProSystem|ProSystem"
  "VirtualJaguar|VirtualJaguar|VirtualJaguar"
  "Mednafen|Mednafen|Mednafen"
  "JollyCV|JollyCV|JollyCV"
  "CrabEmu|CrabEmu|CrabEmu"
  "blueMSX|blueMSX|blueMSX"
  "Nestopia|Nestopia|Nestopia"
  "FCEU|FCEU|FCEU"
  "Gambatte|Gambatte|Gambatte"
  "mGBA|mGBA|mGBA"
  "Dolphin|Dolphin|Dolphin"
  "Bliss|Bliss|Bliss"
  "O2EM|O2EM|O2EM"
  "PokeMini|PokeMini|PokeMini"
  "GenesisPlus|GenesisPlus|GenesisPlus"
  "Flycast|Flycast|Flycast"
  "picodrive|Picodrive|Picodrive"
  "SNES9x|SNES9x|SNES9x"
  "BSNES|BSNES|BSNES"
  "VecXGL|VecXGL|VecXGL"
  "Potator-Core|Potator|Potator"
  "DeSmuME/src/frontend/cocoa/DeSmuME (Latest).xcodeproj|DeSmuME|DeSmuME"
  "PPSSPP/PPSSPP-Core|PPSSPP|PPSSPP"
)

for spec in "${CORE_SPECS[@]}"; do
    IFS='|' read -r project scheme bundle <<< "$spec"
    echo "building: $bundle"
    if [ "$bundle" = "MAME" ]; then
        "$SCRIPT_DIR/build-mame-core.sh"
        stage_core "$REPO_ROOT/MAME/build/XcodeDerived/Build/Products/Release/MAME.oecoreplugin" "$bundle"
        continue
    fi
    if [ "$bundle" = "PPSSPP" ]; then
        ppsspp_root="$REPO_ROOT/PPSSPP/PPSSPP-Core/ppsspp"
        mkdir -p "$ppsspp_root/assets/flash0"
        touch "$ppsspp_root/assets/flash0/.empty"
        if [ ! -f "$ppsspp_root/git-version.cpp" ]; then
            printf '%s\n' '// Generated for the flattened OpenEmu PPSSPP source tree.' 'const char *PPSSPP_GIT_VERSION = "openemu-bundled";' > "$ppsspp_root/git-version.cpp"
        fi
        stage_xcode_core "$project" "$scheme" "$bundle"
        continue
    else
        stage_xcode_core "$project" "$scheme" "$bundle"
        continue
    fi
    stage_core "$DERIVED_ROOT/$bundle/Build/Products/Release/$bundle.oecoreplugin" "$bundle"
done

echo "staging: Arcade RetroArch cores"
stage_arcade_retroarch_cores

if [ -n "$UPDATED_CORE_BUNDLE_DIR" ]; then
    echo "staging: OpenEmuARM 2.2.0 updated core bundles"
    for updated_core in Atari800 blueMSX CrabEmu GenesisPlus JollyCV O2EM Picodrive Potator ProSystem PPSSPP VecXGL; do
        stage_updated_core "$updated_core"
    done
fi

echo "building: PCSX2"
CONFIGURATION=Release "$SCRIPT_DIR/build-armsx2-core.sh"
stage_core "$REPO_ROOT/PCSX2/build/XcodeDerived/Build/Products/Release/PCSX2.oecoreplugin" "PCSX2"

echo "building: FBNeo"
CONFIGURATION=Release DERIVED_DATA="$DERIVED_ROOT/FBNeo" "$SCRIPT_DIR/build-fbneo-openemu-arm64.sh"
stage_core "$DERIVED_ROOT/FBNeo/Build/Products/Release/FBNeo.oecoreplugin" "FBNeo"

echo "building: VICE"
OPENEMU_LIBRETRO_BRIDGE="$BRIDGE" DERIVED_DATA="$DERIVED_ROOT/VICE" \
    "$SCRIPT_DIR/build-vice-openemu-arm64.sh"
stage_core "$DERIVED_ROOT/VICE/Build/Products/Release/VICE.oecoreplugin" "VICE"

echo "building: Geolith"
OPENEMU_LIBRETRO_BRIDGE="$BRIDGE" DERIVED_DATA="$DERIVED_ROOT/Geolith" \
    "$SCRIPT_DIR/build-geolith-openemu-arm64.sh"
stage_core "$DERIVED_ROOT/Geolith/Build/Products/Release/Geolith.oecoreplugin" "Geolith"

echo "building: Azahar"
OPENEMU_LIBRETRO_BRIDGE="$BRIDGE" \
    AZAHAR_DERIVED_DATA="$DERIVED_ROOT/Azahar" \
    DERIVED_DATA="$DERIVED_ROOT/Azahar" \
    "$SCRIPT_DIR/build-azahar-openemu-arm64.sh"
stage_core "$DERIVED_ROOT/Azahar/Build/Products/Release/Azahar.oecoreplugin" "Azahar"

stage_pokemini_system_plugin

echo "updating embedded cores: OpenEmu-Silicon v1.7.0"
"$SCRIPT_DIR/embed-cores-v170.sh" "$APP"

# Some vendored support frameworks ship as universal binaries even when every
# OpenEmu target is built for arm64. Remove only their unused Intel slice from
# the distribution copy, then sign the final app below.
strip_intel_slices() {
    local file arches
    while IFS= read -r -d '' file; do
        arches=$(lipo -archs "$file" 2>/dev/null || true)
        case "$arches" in
            *x86_64*)
                lipo -remove x86_64 "$file" -output "$file"
                echo "removed x86_64 slice: $file"
                ;;
        esac
    done < <(find "$APP/Contents" -type f -print0)
}

strip_intel_slices
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP" || die "final app codesign verification failed"

echo "Complete app: $APP"
du -sh "$APP"
echo "Embedded cores: $(find "$PLUGINS" -maxdepth 1 -type d -name '*.oecoreplugin' | wc -l | tr -d ' ')"
