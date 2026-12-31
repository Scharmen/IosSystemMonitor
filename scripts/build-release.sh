#!/bin/bash
# Builds System & Power Monitor in Release mode and packages it as a DMG and a ZIP in ./dist.
#
# Signs with a Developer ID or Apple Development certificate if there is one, otherwise "ad hoc".
# An ad hoc signature is different for every build, so macOS can fail to recognize an update as the
# same app, for example when it should start at login. Set SIGN_IDENTITY to choose the identity yourself ("-" = ad hoc).
#
# The app isn't notarized, so macOS asks for confirmation the first time it's opened.
# See README.md → Installation.
set -euo pipefail

cd "$(dirname "$0")/.."

NAME="System & Power Monitor"
# The name of the downloads, without characters that need quoting or that GitHub replaces.
FILE="SystemPowerMonitor"

VERSION=$(xcodebuild -project SystemInfo.xcodeproj -target SystemInfo -configuration Release -showBuildSettings 2>/dev/null \
    | awk '/ MARKETING_VERSION / { print $3 }')
# The date and time of the build, e.g. 20261230.2145, so that builds of the same version can be told apart
# (the panel shows it). Numbers in a build number have no leading zeros: 9:05 becomes 905.
BUILD="$(date +%Y%m%d).$((10#$(date +%H%M)))"

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    IDENTITIES=$(security find-identity -v -p codesigning)
    SIGN_IDENTITY="-"
    for KIND in "Developer ID Application" "Apple Development"; do
        if [[ "$IDENTITIES" == *"\"$KIND:"* ]]; then
            SIGN_IDENTITY="$KIND"
            break
        fi
    done
fi
SIGNING=(CODE_SIGN_IDENTITY="$SIGN_IDENTITY" CODE_SIGN_STYLE=Manual)
# With a certificate, the team comes from the project.
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    SIGNING+=(DEVELOPMENT_TEAM="")
fi

echo "Building ${NAME} ${VERSION} (${BUILD}), signed with: ${SIGN_IDENTITY}"

rm -rf build dist
xcodebuild \
    -project SystemInfo.xcodeproj \
    -scheme SystemInfo \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -derivedDataPath build \
    CURRENT_PROJECT_VERSION="$BUILD" \
    "${SIGNING[@]}" \
    build | tail -n 3

APP="build/Build/Products/Release/$NAME.app"
mkdir -p dist/dmg

# Tools that write the layout of the DMG window. They stay out of the system's own Python.
python3 -m venv build/venv
build/venv/bin/pip install --quiet --disable-pip-version-check ds_store==1.3.4 mac_alias==2.2.4

# DMG with a shortcut to /Applications for drag-and-drop installation, a custom volume icon,
# and a window in the style of the app icon.
cp -R "$APP" dist/dmg/
ln -s /Applications dist/dmg/Applications
cp scripts/assets/SystemInfo.icns dist/dmg/.VolumeIcon.icns
tiffutil -cathidpicheck scripts/assets/dmg-background.png scripts/assets/dmg-background@2x.png \
   -out dist/dmg/.background.tiff
hdiutil create -quiet -volname "$NAME $VERSION" -srcfolder dist/dmg -ov -format UDRW dist/rw.dmg
MOUNT=$(hdiutil attach -nobrowse dist/rw.dmg | awk -F'\t' '/\/Volumes\// { print $NF }')
SetFile -a C "$MOUNT"
build/venv/bin/python scripts/dmg-window.py "$MOUNT" "$NAME $VERSION"
hdiutil detach -quiet "$MOUNT"
hdiutil convert -quiet dist/rw.dmg -format UDZO -o "dist/$FILE-$VERSION.dmg"
rm -rf dist/dmg dist/rw.dmg
# Give the DMG file itself the app icon too.
sips -i scripts/assets/icon-1024.png >/dev/null
DeRez -only icns scripts/assets/icon-1024.png > dist/icon.rsrc
Rez -append dist/icon.rsrc -o "dist/$FILE-$VERSION.dmg"
SetFile -a C "dist/$FILE-$VERSION.dmg"
rm dist/icon.rsrc

# ZIP as an alternative download.
ditto -c -k --keepParent "$APP" "dist/$FILE-$VERSION.zip"

echo "Done:"
ls -lh dist
