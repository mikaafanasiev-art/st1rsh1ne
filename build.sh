#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Build requires macOS with Xcode (or use the included GitHub Actions workflow)." >&2; exit 1
fi
command -v xcrun >/dev/null || { echo "Xcode required" >&2; exit 1; }
MODE="${1:-all}"
case "$MODE" in all|--compile-only|--package-only) ;; *) echo "Usage: $0 [--compile-only|--package-only]" >&2; exit 2 ;; esac
BUILD="$PWD/build"
APP="$BUILD/Payload/St1rsh1ne.app"
if [[ "$MODE" != --package-only ]]; then
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANG="$(xcrun --sdk iphoneos --find clang)"
rm -rf "$BUILD"
mkdir -p "$APP" "$BUILD/obj"
COMMON=(-arch arm64 -isysroot "$SDK" -miphoneos-version-min=15.0 -O2 -Wall -Wextra)
"$CLANG" "${COMMON[@]}" -std=c11 -c Sources/LEDLevels.c -o "$BUILD/obj/LEDLevels.o"
for file in SSTorch main; do
  "$CLANG" "${COMMON[@]}" -fobjc-arc -fobjc-exceptions -c "Sources/$file.m" -o "$BUILD/obj/$file.o"
done
"$CLANG" "${COMMON[@]}" "$BUILD"/obj/*.o -framework Foundation -framework UIKit -framework CoreFoundation -framework CoreGraphics -framework QuartzCore -framework CoreMedia -framework AVFoundation -o "$APP/St1rsh1ne"
if /usr/bin/strings "$APP/St1rsh1ne" | grep -E 'BWFigCaptureDeviceVendor|copyDeviceForClient:|TorchManualParameters' >/dev/null; then
  echo "Unexpected legacy camera call" >&2
  exit 1
fi
cp Resources/Info.plist "$APP/Info.plist"
cp Resources/AppIcon60*.png "$APP/"
cp THIRD_PARTY.txt "$APP/"
plutil -lint "$APP/Info.plist" entitlements.plist
xcrun lipo "$APP/St1rsh1ne" -verify_arch arm64
fi
if [[ "$MODE" == --compile-only ]]; then
  echo "Compiled arm64 app: $APP"
  exit 0
fi
command -v ldid >/dev/null || { echo "Install ldid: brew install ldid" >&2; exit 1; }
[[ -x "$APP/St1rsh1ne" ]] || { echo "Compile the app first." >&2; exit 1; }
ldid -Sentitlements.plist "$APP/St1rsh1ne"
ldid -e "$APP/St1rsh1ne" > "$BUILD/signed-entitlements.plist"
plutil -lint "$BUILD/signed-entitlements.plist"
python3 - <<'PY'
import plistlib
with open("entitlements.plist", "rb") as f:
    expected = plistlib.load(f)
with open("build/signed-entitlements.plist", "rb") as f:
    actual = plistlib.load(f)
assert all(actual.get(k) == v for k, v in expected.items()), "Missing or changed signing entitlements"
print("Requested entitlements verified")
PY
xcrun lipo "$APP/St1rsh1ne" -verify_arch arm64
(cd "$BUILD" && /usr/bin/zip -qr St1rsh1ne-0.4.5.ipa Payload)
unzip -tq "$BUILD/St1rsh1ne-0.4.5.ipa"
echo "IPA: $BUILD/St1rsh1ne-0.4.5.ipa"
