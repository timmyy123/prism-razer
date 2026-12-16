#!/bin/zsh
# Builds Prism.app (release) into ./build: this Mac's chip only, or Apple silicon + Intel with UNIVERSAL=1.
# Signs with your Developer ID if the keychain has one (hardened runtime + timestamp), else ad hoc.
# `./build.sh install` also installs to /Applications. For a distributable, notarized DMG use ./release.sh.
set -euo pipefail
cd "$(dirname "$0")"
# Sign with the keychain's Developer ID by default: the same signature every build keeps the
# Accessibility / Input Monitoring grants. Falls back to ad hoc when there is none.
: ${SIGN_ID:=$(security find-identity -v -p codesigning | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"' || true)}
: ${SIGN_ID:=-}
# Local builds compile for this Mac's chip only; release.sh sets UNIVERSAL=1 for Apple silicon + Intel.
if [ "${UNIVERSAL:-}" = 1 ]; then ARCHS=(--arch arm64 --arch x86_64); else ARCHS=(--arch "$(uname -m)"); fi
# Low priority on half the cores, so the Mac stays responsive while it compiles.
nice -n 15 swift build -c release -j $(( $(sysctl -n hw.ncpu) / 2 )) "${ARCHS[@]}"
BIN=$(swift build -c release "${ARCHS[@]}" --show-bin-path)/Prism
APP=build/Prism.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Prism"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ ! -f Resources/AppIcon.icns ] || [ Tools/make_icon.swift -nt Resources/AppIcon.icns ]; then
  rm -rf build/AppIcon.iconset && swift Tools/make_icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Translations: regenerate (fails if any UI string lacks a translation), then bundle.
python3 -I Tools/gen_locales.py
for l in Resources/*.lproj; do ditto "$l" "$APP/Contents/Resources/$(basename "$l")"; done
strip -x "$APP/Contents/MacOS/Prism"
if [ "${SIGN_ID:--}" = "-" ]; then
  codesign --force --sign - "$APP"
else
  # Real identity: hardened runtime + secure timestamp, both required for notarization.
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
  codesign --verify --strict --verbose=1 "$APP"
fi
echo "Built $APP ($(du -sh "$APP" | cut -f1))"
# ./build.sh install  → replace /Applications/Prism.app and relaunch it.
if [ "${1:-}" = "install" ]; then
  osascript -e 'quit app "Prism"' >/dev/null 2>&1 || true
  sleep 1
  rm -rf /Applications/Prism.app
  ditto "$APP" /Applications/Prism.app
  open /Applications/Prism.app
  echo "Installed /Applications/Prism.app"
fi
