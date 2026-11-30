#!/bin/bash
# Build Browser Picker.app.  Usage: ./build.sh          -> build/Browser Picker.app
#                                   ./build.sh install  -> also copy to /Applications (or ~/Applications) and launch
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Browser Picker.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"

swiftc -O -target "$(uname -m)-apple-macos13.0" \
    -o "$APP/Contents/MacOS/BrowserPicker" Sources/*.swift

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
    DEST=/Applications
    [[ -w "$DEST" ]] || DEST="$HOME/Applications"
    mkdir -p "$DEST"
    pkill -x BrowserPicker 2>/dev/null || true
    rm -rf "$DEST/Browser Picker.app"
    cp -R "$APP" "$DEST/"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
        -f "$DEST/Browser Picker.app"
    echo "Installed to $DEST/Browser Picker.app"
    open "$DEST/Browser Picker.app"
fi
