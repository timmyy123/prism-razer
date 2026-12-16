#!/bin/zsh
# Builds signed (and, with NOTARY_PROFILE, notarized + stapled) Prism DMGs (universal, Apple silicon, Intel) for distribution outside the App Store.
#
# One-time notarization setup (asks for an app-specific password from appleid.apple.com):
#   xcrun notarytool store-credentials prism-notary --apple-id <your Apple ID> --team-id <team id>
# Then:
#   NOTARY_PROFILE=prism-notary ./release.sh
set -euo pipefail
cd "$(dirname "$0")"

: ${SIGN_ID:=$(security find-identity -v -p codesigning | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"' || true)}
if [ -z "$SIGN_ID" ]; then echo "No 'Developer ID Application' identity in the keychain."; exit 1; fi
echo "Signing with: $SIGN_ID"

UNIVERSAL=1 SIGN_ID="$SIGN_ID" ./build.sh

APP=build/Prism.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")

# One DMG per download: universal, Apple silicon only, Intel only. The single-architecture apps are
# the universal build thinned with lipo and signed again (thinning invalidates the signature).
make_dmg() { # name, arch ("" = universal)
  local name=$1 arch=$2 dmg="build/Prism-$VERSION$1.dmg" stage=build/dmg app=build/dmg/Prism.app
  rm -rf "$stage" "$dmg"
  mkdir -p "$stage"
  ditto "$APP" "$app"
  if [ -n "$arch" ]; then
    lipo "$app/Contents/MacOS/Prism" -thin "$arch" -output "$app/Contents/MacOS/Prism.thin"
    mv "$app/Contents/MacOS/Prism.thin" "$app/Contents/MacOS/Prism"
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$app"
    codesign --verify --strict "$app"
  fi
  ln -s /Applications "$stage/Applications"
  hdiutil create -quiet -volname "Prism $VERSION" -srcfolder "$stage" -fs APFS -format ULFO "$dmg"
  rm -rf "$stage"
  # hdiutil can leave the new image attached; notarytool then hangs on it.
  hdiutil info | awk -v p="$PWD/$dmg" '$1=="image-path" {on=($3==p)} on && $1 ~ /^\/dev\/disk[0-9]+$/ {print $1; on=0}' |
    while read -r dev; do hdiutil detach "$dev" -force >/dev/null; done
  codesign --force --timestamp --sign "$SIGN_ID" "$dmg"
  DMGS+=("$dmg")
}
DMGS=()
make_dmg "-universal" ""
make_dmg "-arm64" arm64
make_dmg "-x64" x86_64

if [ -n "${NOTARY_PROFILE:-}" ]; then
  for dmg in $DMGS; do
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
    echo "Notarized: $dmg ($(du -h "$dmg" | cut -f1))"
  done
  xcrun stapler staple "$APP"
else
  echo "Signed but NOT notarized: $DMGS"
  echo "Gatekeeper will warn on other Macs until they are notarized (see the top of this script)."
fi
