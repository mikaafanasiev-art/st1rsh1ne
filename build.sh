#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Build requires macOS with Xcode (or use the included GitHub Actions workflow)." >&2; exit 1
fi
command -v xcrun >/dev/null || { echo "Xcode required" >&2; exit 1; }
command -v ldid >/dev/null || { echo "Install ldid: brew install ldid" >&2; exit 1; }
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANG="$(xcrun --sdk iphoneos --find clang)"
BUILD="$PWD/build"
APP="$BUILD/Payload/St1rsh1ne.app"
rm -rf "$BUILD"
mkdir -p "$APP" "$BUILD/obj"
COMMON=(-arch arm64 -isysroot "$SDK" -miphoneos-version-min=15.0 -O2 -Wall -Wextra)
"$CLANG" "${COMMON[@]}" -std=c11 -c Sources/LEDLevels.c -o "$BUILD/obj/LEDLevels.o"
for file in SSTorch main; do
  "$CLANG" "${COMMON[@]}" -fobjc-arc -fobjc-exceptions -c "Sources/$file.m" -o "$BUILD/obj/$file.o"
done
"$CLANG" "${COMMON[@]}" "$BUILD"/obj/*.o -framework Foundation -framework UIKit -framework CoreFoundation -framework CoreGraphics -framework QuartzCore -framework CoreMedia -framework AVFoundation -o "$APP/St1rsh1ne"
cp Resources/Info.plist "$APP/Info.plist"
cp Resources/AppIcon60*.png "$APP/"
cp THIRD_PARTY.txt "$APP/"
plutil -lint "$APP/Info.plist" entitlements.plist
ldid -Sentitlements.plist "$APP/St1rsh1ne"
ldid -e "$APP/St1rsh1ne" > "$BUILD/signed-entitlements.plist"
plutil -lint "$BUILD/signed-entitlements.plist"
xcrun lipo -verify_arch arm64 "$APP/St1rsh1ne"
(cd "$BUILD" && /usr/bin/zip -qr St1rsh1ne-0.3.0.ipa Payload)
unzip -tq "$BUILD/St1rsh1ne-0.3.0.ipa"
echo "IPA: $BUILD/St1rsh1ne-0.3.0.ipa"
