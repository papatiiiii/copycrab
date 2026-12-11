#!/bin/zsh
# Builds a Developer ID signed, notarised and stapled Copycrab DMG in dist/.
#
# One-time setup (secrets live in your keychain, never in this repo):
#   1. Xcode › Settings › Accounts › Manage Certificates › + › Developer ID Application
#   2. xcrun notarytool store-credentials copycrab-notary \
#        --apple-id <your Apple ID> --team-id T3KL76AHZ5
#      (paste an app-specific password from account.apple.com when asked)
#
# Usage: tools/release.sh
set -euo pipefail

TEAM_ID="T3KL76AHZ5"
PROFILE="${NOTARY_PROFILE:-copycrab-notary}"
ROOT="${0:A:h:h}"
WORK="$ROOT/build/release"
cd "$ROOT"

VERSION=$(xcodebuild -project Copycrab.xcodeproj -scheme Copycrab -configuration Release \
  -showBuildSettings 2>/dev/null | awk '/ MARKETING_VERSION =/ {print $3; exit}')
DMG="$ROOT/dist/Copycrab-$VERSION.dmg"

rm -rf "$WORK" && mkdir -p "$WORK" "$ROOT/dist"

cat > "$WORK/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>destination</key><string>export</string>
</dict></plist>
EOF

echo "› Archiving $VERSION"
xcodebuild -project Copycrab.xcodeproj -scheme Copycrab -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$WORK/Copycrab.xcarchive" archive -quiet

echo "› Signing with Developer ID"
xcodebuild -exportArchive -archivePath "$WORK/Copycrab.xcarchive" \
  -exportOptionsPlist "$WORK/ExportOptions.plist" -exportPath "$WORK/export" \
  -allowProvisioningUpdates -quiet
APP="$WORK/export/Copycrab.app"
codesign --verify --deep --strict "$APP"

echo "› Making DMG"
mkdir -p "$WORK/dmg"
cp -R "$APP" "$WORK/dmg/"
ln -s /Applications "$WORK/dmg/Applications"
rm -f "$DMG"
hdiutil create -volname "Copycrab" -srcfolder "$WORK/dmg" -fs HFS+ -format UDZO -ov "$DMG" -quiet
codesign --sign "Developer ID Application" --timestamp "$DMG"

echo "› Notarising (usually a few minutes)"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait

echo "› Stapling"
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"

echo "✓ $DMG"
