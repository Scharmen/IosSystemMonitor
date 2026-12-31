#!/bin/bash
# Archives System & Power Monitor and exports the signed package for the Mac App Store to ./dist/app-store.
# It doesn't upload anything. Upload the .pkg with Apple's Transporter app, or open the
# archive in Xcode (Window > Organizer) and choose Distribute App.
#
# Needs a paid Apple Developer Program membership, with that account signed in in Xcode > Settings.
# Xcode creates the certificates and the provisioning profile if they are missing.
set -euo pipefail

cd "$(dirname "$0")/.."

# The App Store only accepts a build number that is higher than the last one, so use the date and time (UTC).
BUILD="$(date -u +%Y%m%d).$((10#$(date -u +%H%M)))"
ARCHIVE="build/app-store/SystemInfo.xcarchive"
OPTIONS="build/app-store/ExportOptions.plist"

rm -rf build/app-store dist/app-store
mkdir -p build/app-store

xcodebuild \
    -project SystemInfo.xcodeproj \
    -scheme SystemInfo \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates \
    CURRENT_PROJECT_VERSION="$BUILD" \
    archive | tail -n 3

cat > "$OPTIONS" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>export</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
PLIST

xcodebuild \
    -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportOptionsPlist "$OPTIONS" \
    -exportPath dist/app-store \
    -allowProvisioningUpdates | tail -n 3

echo "Done (build ${BUILD}):"
ls -lh dist/app-store
