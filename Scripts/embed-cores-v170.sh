#!/usr/bin/env bash
# Replace selected app-bundled cores with verified OpenEmu-Silicon v1.7.0 builds.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() {
  echo "error: $*" >&2
  exit 1
}

[ "$#" -eq 1 ] || die "usage: $0 /path/to/OpenEmu.app"
APP="$1"
PLUGINS="$APP/Contents/PlugIns/Cores"
[ -d "$PLUGINS" ] || die "app core directory not found: $PLUGINS"

CORE_CACHE_DIR="${OPENEMU_CORE_V170_CACHE:-$HOME/Library/Caches/OpenEmuARM/cores-v1.7.0}"
REFRESH_REVISION="${BUNDLED_CORE_REFRESH_REVISION:-20261201.1}"
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/openemu-core-v170.XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT
mkdir -p "$CORE_CACHE_DIR"

CORE_ASSETS=(
  "Azahar|0.1.0.0|24d0bd54b13ca3e23aade8c8a25ca9f70c60b8daae360da372a99deca061c390"
  "Bliss|2.1.4|0b222b6c2f1801ea5c4b8aebe42eea9b1badf1a1b9b33713657e2f385ee8683d"
  "Dolphin|5.0.16211.3|deb793239ddcbd97a88c14dfcbda9e44ab06d0f51aafd709c082b0c364a9c635"
  "FBNeo|1.0.0.0|39b43de3a09e007b77495bdb17cb99f830aad1e759f3165efc1a253b09cad70d"
  "Flycast|2.4.4|b3fc7aa911468148b53a0234afec3d21bc9fd4ceb4d9ee0664c1a721bd16d469"
  "Gambatte|0.5.7|36ffc316719ebfffd59c8e1660cb25ab581ce17c87e1637e3aaa080ce40157c9"
  "GenesisPlus|1.7.5.10|5e22777343749640e7910540bcd0658b8119d8d22a7cb9fc375b536238af5728"
  "JollyCV|1.0.4|48616df472411d90bd3f378d4713a42a7ce4b1058b4228899821bba747df1b59"
  "MAME|0.289.0.0|e92df61987b9862939545d55bd7954866da4430a90589d05976fb31396dfa3dd"
  "Mednafen|1.26.8.3|db437203b3087e748e3f4d40adefa5a262578964450d66449271faa4da6ef69b"
  "mGBA|0.10.10.3|894cbba494e6d73a6f3a4129216fd7c2238102652ff9eefd46241a2402849d40"
  "PCSX2|0.1.0.0|a64e71442390d96222d8ba380eca625ee24c27140478b9566d30333d6bfebae8"
  "PPSSPP|1.14.11|ed2c4052609bc50ad36fe92275283fe5be9a4764afa2a3987d259f110603ebdb"
  "VirtualJaguar|2.1.3|7940deb2f4cf90d8ee93031b6453cf3b92564fdd057c9c06f6e3bdc7e2e7bb39"
)

for spec in "${CORE_ASSETS[@]}"; do
  IFS='|' read -r name version expected_sha <<< "$spec"
  zip="$CORE_CACHE_DIR/$name.oecoreplugin.zip"
  url="https://github.com/OpenEmu-Silicon/OpenEmu-Silicon/releases/download/cores-v1.7.0/$name.oecoreplugin.zip"

  if [ ! -f "$zip" ] || [ "$(shasum -a 256 "$zip" | awk '{print $1}')" != "$expected_sha" ]; then
    rm -f "$zip"
    curl --fail --location --silent --show-error "$url" --output "$zip" \
      || die "could not download $name v$version"
  fi

  actual_sha="$(shasum -a 256 "$zip" | awk '{print $1}')"
  [ "$actual_sha" = "$expected_sha" ] || die "SHA-256 mismatch for $name v$version"

  extracted="$STAGING_DIR/$name"
  mkdir -p "$extracted"
  ditto -x -k "$zip" "$extracted"
  bundle="$extracted/$name.oecoreplugin"
  info="$bundle/Contents/Info.plist"
  [ -f "$info" ] || die "$name bundle is missing Info.plist"

  bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info")"
  bundle_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$info")"
  executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$info")"
  [ "$bundle_id" = "org.openemu.$name" ] || die "$name has unexpected bundle ID: $bundle_id"
  [ "$bundle_version" = "$version" ] || die "$name has unexpected version: $bundle_version"
  [ -f "$bundle/Contents/MacOS/$executable" ] || die "$name executable is missing"
  lipo -archs "$bundle/Contents/MacOS/$executable" | tr ' ' '\n' | grep -qx arm64 \
    || die "$name does not contain an arm64 executable"

  while IFS= read -r -d '' binary; do
    architectures="$(lipo -archs "$binary" 2>/dev/null || true)"
    [ -n "$architectures" ] || continue
    case " $architectures " in
      *" arm64 "*) ;;
      *) die "$name contains a binary without arm64: $binary" ;;
    esac
    case " $architectures " in
      *" x86_64 "*)
        lipo "$binary" -thin arm64 -output "$binary.arm64"
        mv -f "$binary.arm64" "$binary"
        ;;
    esac
  done < <(find "$bundle" -type f -print0)

  /usr/libexec/PlistBuddy -c 'Delete :OEBundledCoreRefreshRevision' "$info" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :OEBundledCoreRefreshRevision string $REFRESH_REVISION" "$info"
  codesign --force --deep --sign - "$bundle"
  codesign --verify --deep --strict "$bundle" || die "codesign failed for $name"
  echo "validated: $name $version (arm64)"
done

for spec in "${CORE_ASSETS[@]}"; do
  IFS='|' read -r name version _ <<< "$spec"
  destination="$PLUGINS/$name.oecoreplugin"
  rm -rf "$destination"
  ditto "$STAGING_DIR/$name/$name.oecoreplugin" "$destination"
  echo "embedded: $name $version"
done

echo "Embedded OpenEmu-Silicon Emulation Cores v1.7.0 in $APP"
