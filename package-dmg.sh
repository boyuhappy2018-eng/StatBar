#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h}"
APP_SOURCE="$PROJECT_DIR/build/StatBar.app"
DIST_DIR="$PROJECT_DIR/dist"

if [[ "${1:-}" != "--skip-build" ]]; then
  "$PROJECT_DIR/build.sh"
fi

if [[ ! -d "$APP_SOURCE" ]]; then
  echo "StatBar.app is missing. Run ./build.sh first." >&2
  exit 1
fi

VERSION="$(plutil -extract CFBundleShortVersionString raw "$APP_SOURCE/Contents/Info.plist")"
DMG_PATH="$DIST_DIR/StatBar-$VERSION-AppleSilicon.dmg"
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp/}StatBar-dmg.XXXXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT

mkdir -p "$DIST_DIR" "$STAGING_DIR/StatBar $VERSION"
VOLUME_DIR="$STAGING_DIR/StatBar $VERSION"
ditto --noextattr "$APP_SOURCE" "$VOLUME_DIR/StatBar.app"
ln -s /Applications "$VOLUME_DIR/Applications"

# iCloud-backed project folders may add metadata that invalidates ad-hoc signing.
# Sign the clean copy at its final location inside the disk image source.
xattr -cr "$VOLUME_DIR/StatBar.app"
codesign --force --sign - "$VOLUME_DIR/StatBar.app/Contents/Helpers/StatBarSMCHelper"
if [[ -d "$VOLUME_DIR/StatBar.app/Contents/PlugIns/StatBarControls.appex" ]]; then
  codesign --force --sign - "$VOLUME_DIR/StatBar.app/Contents/PlugIns/StatBarControls.appex"
fi
codesign --force --sign - --identifier com.statbar.app "$VOLUME_DIR/StatBar.app"
codesign --verify --deep --strict "$VOLUME_DIR/StatBar.app"

hdiutil create -srcfolder "$VOLUME_DIR" -volname "StatBar $VERSION" \
  -fs HFS+ -format UDZO -ov "$DMG_PATH"
(cd "$DIST_DIR" && shasum -a 256 "${DMG_PATH:t}" > "${DMG_PATH:t}.sha256")
echo "Created: $DMG_PATH"
echo "SHA-256: $(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
