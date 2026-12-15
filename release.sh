#!/bin/zsh
# Builds a signed (and, with NOTARY_PROFILE, notarized + stapled) Prism DMG for distribution outside the App Store.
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

SIGN_ID="$SIGN_ID" ./build.sh

APP=build/Prism.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG=build/Prism-$VERSION.dmg
STAGE=build/dmg
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Prism.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Prism $VERSION" -srcfolder "$STAGE" -fs APFS -format ULFO "$DMG"
rm -rf "$STAGE"
codesign --force --timestamp --sign "$SIGN_ID" "$DMG"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  xcrun stapler staple "$APP"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
  echo "Notarized: $DMG"
else
  echo "Signed but NOT notarized: $DMG"
  echo "Gatekeeper will warn on other Macs until it is notarized (see the top of this script)."
fi
