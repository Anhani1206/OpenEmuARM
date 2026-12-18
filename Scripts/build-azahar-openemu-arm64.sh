#!/usr/bin/env bash
# Build and package the official Azahar libretro core as a self-contained
# Apple Silicon OpenEmu core plugin.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
CONFIGURATION="${CONFIGURATION:-Release}"
AZAHAR_BUILD_DIR="${AZAHAR_BUILD_DIR:-/tmp/openemu-azahar-libretro-arm64}"
DERIVED_DATA="${DERIVED_DATA:-/tmp/OpenEmu-Azahar-DD}"
PRODUCTS="$DERIVED_DATA/Build/Products/$CONFIGURATION"
PLUGIN="$PRODUCTS/Azahar.oecoreplugin"
BRIDGE="${OPENEMU_LIBRETRO_BRIDGE:-}"

die() { echo "error: $*" >&2; exit 1; }

[ -n "$BRIDGE" ] || die "OPENEMU_LIBRETRO_BRIDGE is required"
[ -f "$BRIDGE" ] || die "OpenEmu libretro bridge not found: $BRIDGE"

AZAHAR_ROOT="${AZAHAR_ROOT:-/tmp/azahar-upstream}"
AZAHAR_ROOT="$AZAHAR_ROOT" \
AZAHAR_BUILD_DIR="$AZAHAR_BUILD_DIR" \
CONFIGURATION="$CONFIGURATION" \
  "$SCRIPT_DIR/build-azahar-libretro-arm64.sh"

LIBRETRO="$AZAHAR_BUILD_DIR/bin/$CONFIGURATION/azahar_libretro.dylib"
[ -f "$LIBRETRO" ] || die "Azahar libretro dylib was not produced: $LIBRETRO"
AZAHAR_VERSION="$(git -C "$AZAHAR_ROOT" describe --tags --always --long 2>/dev/null || git -C "$AZAHAR_ROOT" rev-parse --short HEAD)"
[ -n "$AZAHAR_VERSION" ] || die "Could not determine the Azahar engine version"

rm -rf "$PLUGIN"
mkdir -p "$PLUGIN/Contents/MacOS" "$PLUGIN/Contents/Resources"
cp -f "$BRIDGE" "$PLUGIN/Contents/MacOS/Azahar"
cp -f "$LIBRETRO" "$PLUGIN/Contents/Resources/azahar_libretro.dylib"

cat > "$PLUGIN/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>English</string>
<key>CFBundleExecutable</key><string>Azahar</string>
<key>CFBundleIdentifier</key><string>org.openemu.Azahar</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>Azahar</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleShortVersionString</key><string>${AZAHAR_VERSION}</string>
<key>CFBundleVersion</key><string>${AZAHAR_VERSION}</string>
<key>NSPrincipalClass</key><string>OEGameCoreController</string>
<key>OEGameCoreClass</key><string>OELibretroCoreTranslator</string>
<key>OEGameCoreName</key><string>Azahar</string>
<key>OELibretroCorePath</key><string>../Resources/azahar_libretro.dylib</string>
<key>OESystemIdentifiers</key><array><string>openemu.system.3ds</string></array>
<key>OEGameCorePlayerCount</key><integer>2</integer>
<key>OEBridgeVersion</key><string>23</string>
<key>OEBundledCoreRefreshRevision</key><string>20261201.1</string>
<key>OEGameCoreOptions</key><dict>
  <key>openemu.system.3ds</key>
  <dict>
    <key>OEGameCoreSupportsDisplayModeChange</key><true/>
  </dict>
</dict>
</dict></plist>
PLIST

codesign --force --sign - "$PLUGIN"
codesign --verify --deep --strict "$PLUGIN"
[ "$(lipo -archs "$PLUGIN/Contents/Resources/azahar_libretro.dylib")" = "arm64" ] \
  || die "Azahar bundle is not arm64-only"

echo "Built OpenEmu core: $PLUGIN"
