#!/bin/bash
# Builds "Disk Map.app" (Apple silicon + Intel) and a drag-to-install DMG in ./dist.
#
# Optional environment variables:
#   VERSION          app version (default 1.0.0)
#   PROJECT_URL      website shown in Help › Disk Map Website (e.g. your GitHub repo)
#   SIGN_IDENTITY    "Developer ID Application: Your Name (TEAMID)"; default is ad-hoc signing
#   NOTARY_PROFILE   notarytool keychain profile; if set (with SIGN_IDENTITY), the DMG is notarized
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${VERSION:-1.0.0}"
PROJECT_URL="${PROJECT_URL:-}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
APP="dist/Disk Map.app"
DMG="dist/DiskMap-$VERSION.dmg"
BUILD="build"

rm -rf "$BUILD" dist && mkdir -p "$BUILD" dist

echo "▸ Compiling"
for arch in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 -target "$arch-apple-macos12.0" \
    -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    Sources/*.swift -o "$BUILD/DiskMap-$arch"
done
lipo -create "$BUILD/DiskMap-arm64" "$BUILD/DiskMap-x86_64" -output "$BUILD/DiskMap"

echo "▸ Assembling app bundle"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/DiskMap" "$APP/Contents/MacOS/DiskMap"
cp Resources/app.html "$APP/Contents/Resources/"
sed -e "s|__VERSION__|$VERSION|g" -e "s|__PROJECT_URL__|$PROJECT_URL|g" Resources/Info.plist > "$APP/Contents/Info.plist"
printf "APPL????" > "$APP/Contents/PkgInfo"

echo "▸ Icon"
ICON="$BUILD/icon"; mkdir -p "$ICON/AppIcon.iconset"
if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
elif qlmanage -t -s 1024 -o "$ICON" Resources/icon.svg >/dev/null 2>&1 && [ -f "$ICON/icon.svg.png" ]; then
  for s in 16 32 128 256 512; do
    sips -z $s $s "$ICON/icon.svg.png" --out "$ICON/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$ICON/icon.svg.png" --out "$ICON/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICON/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
else
  echo "  (could not render icon, continuing without it)"
fi

echo "▸ Signing ($([ "$SIGN_IDENTITY" = "-" ] && echo ad-hoc || echo "$SIGN_IDENTITY"))"
KC_ARGS=(); [ -n "${NOTARY_KEYCHAIN:-}" ] && KC_ARGS=(--keychain "$NOTARY_KEYCHAIN")
notarize() {  # notarize a .zip or .dmg and fail loudly with Apple's log if it's rejected
  local out id
  out=$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" ${KC_ARGS[@]+"${KC_ARGS[@]}"} --wait 2>&1) || true
  echo "$out" | sed 's/^/  /'
  if ! echo "$out" | grep -q "status: Accepted"; then
    id=$(echo "$out" | awk '/^  *id:/{print $2; exit}')
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" ${KC_ARGS[@]+"${KC_ARGS[@]}"} || true
    echo "✗ Notarization failed"; exit 1
  fi
}

if [ "$SIGN_IDENTITY" = "-" ]; then
  codesign --force --deep --sign - "$APP"
else
  # Hardened runtime + secure timestamp are required for notarization.
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --strict --verbose=2 "$APP"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "▸ Notarizing app"
    ditto -c -k --keepParent "$APP" "$BUILD/app.zip"
    notarize "$BUILD/app.zip"
    xcrun stapler staple "$APP"   # works offline, even after it's copied out of the DMG
  fi
fi

echo "▸ Disk image"
STAGE="$BUILD/dmg"; mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Disk Map.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Disk Map" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
if [ "$SIGN_IDENTITY" != "-" ]; then
  codesign --sign "$SIGN_IDENTITY" --timestamp "$DMG"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "▸ Notarizing disk image"
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature -v "$DMG" || true
    spctl --assess --type execute -v "$APP"
  fi
fi

rm -rf "$BUILD"
echo "✓ $APP"
echo "✓ $DMG ($(du -h "$DMG" | cut -f1))"
