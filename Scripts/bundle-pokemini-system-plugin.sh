#!/usr/bin/env bash
# Build and install the Pokémon Mini system plugin into an OpenEmu app bundle.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"

APP="${1:-}"
if [ -z "$APP" ] || [ ! -d "$APP" ] || [[ "$APP" != *.app ]]; then
  echo "Usage: $0 /path/to/OpenEmu.app" >&2
  exit 2
fi

SOURCE="$REPO_ROOT/OpenEmu/SystemPlugins/Pokemon mini"
BUNDLE="$APP/Contents/PlugIns/Systems/Pokemon mini.oesystemplugin"
RESOURCES="$BUNDLE/Contents/Resources"
EXECUTABLE="$BUNDLE/Contents/MacOS/Pokemon mini"
DERIVED_DATA="${POKEMINI_DERIVED_DATA:-${TMPDIR:-/tmp}/OpenEmu-PokeMini-Release}"

[ -d "$SOURCE" ] || { echo "PokeMini system plugin source is missing: $SOURCE" >&2; exit 1; }
[ -d "$APP/Contents/Frameworks/OpenEmuSystem.framework" ] \
  || { echo "OpenEmuSystem.framework is missing from: $APP" >&2; exit 1; }

echo "Bundling Pokémon Mini system plugin into $APP"
rm -rf "$BUNDLE"
mkdir -p "$RESOURCES" "$(dirname "$EXECUTABLE")" "$DERIVED_DATA/module-cache"

xcrun clang -bundle -fobjc-arc -fmodules \
  -arch arm64 -mmacosx-version-min=11.0 \
  -F"$APP/Contents/Frameworks" \
  -I"$REPO_ROOT/OpenEmu-SDK" \
  -I"$REPO_ROOT/OpenEmu-SDK/OpenEmuSystem" \
  -I"$SOURCE" \
  "$SOURCE/OEPMSystemResponder.m" \
  -framework OpenEmuSystem -framework Cocoa \
  -o "$EXECUTABLE"

cp "$SOURCE/Keyboard-Mappings.plist" "$RESOURCES/"
cp "$SOURCE/Controller-Mappings.plist" "$RESOURCES/"
cp "$SOURCE/Controller-Preferences.plist" "$RESOURCES/"
CLANG_MODULE_CACHE_PATH="$DERIVED_DATA/module-cache" xcrun actool \
  "$SOURCE/Images.xcassets" --compile "$RESOURCES" \
  --platform macosx --minimum-deployment-target 11.0 \
  --output-partial-info-plist "$DERIVED_DATA/assets.plist" >/dev/null

cp "$SOURCE/Pokemon mini-Info.plist" "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable Pokemon mini" "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier org.openemu.PokemonMini" "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName Pokemon mini" "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundlePackageType BNDL" "$BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDevelopmentRegion en" "$BUNDLE/Contents/Info.plist"

codesign --force --deep --sign - "$BUNDLE"
codesign --verify --deep --strict "$BUNDLE"
echo "OK: Pokémon Mini system plugin bundled"
