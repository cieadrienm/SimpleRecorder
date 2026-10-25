#!/bin/sh
# Builds SimpleRecorder.app, packages it into build/SimpleRecorder-<version>.zip,
# computes its SHA-256 checksum, and prints the JSON update manifest snippet.
#
#   Scripts/package-release.sh
#   SKIP_BUILD=1 Scripts/package-release.sh   packages an existing build/SimpleRecorder.app
#   DOWNLOAD_BASE_URL="https://github.com/cieadrienm/SimpleRecorder/releases/download/v0.9.1" Scripts/package-release.sh
set -e
cd "$(dirname "$0")/.."

if [ "${SKIP_BUILD:-0}" != "1" ] || [ ! -d "build/SimpleRecorder.app" ]; then
    Scripts/bundle.sh
fi

APP="build/SimpleRecorder.app"
PLIST="$APP/Contents/Info.plist"
if [ ! -f "$PLIST" ]; then
    echo "error: $PLIST not found" >&2
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PLIST")"
ZIP_NAME="SimpleRecorder-${VERSION}.zip"
ZIP_PATH="build/${ZIP_NAME}"

rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP_PATH"

SHA256="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
BASE_URL="${DOWNLOAD_BASE_URL:-https://github.com/cieadrienm/SimpleRecorder/releases/download/v${VERSION}}"
DOWNLOAD_URL="${BASE_URL}/${ZIP_NAME}"

echo "Archive: $ZIP_PATH" >&2
echo "Version: $VERSION (build $BUILD)" >&2
echo "SHA-256: $SHA256" >&2
echo "" >&2

cat <<EOF
{
  "net.cieadrienm.simplerecorder": {
    "version": "${VERSION}",
    "build": ${BUILD},
    "url": "${DOWNLOAD_URL}",
    "sha256": "${SHA256}",
    "notes_fr": "Mise à jour SimpleRecorder v${VERSION}",
    "notes_en": "SimpleRecorder v${VERSION} update"
  }
}
EOF
