#!/bin/bash
# Builds HostDeck.app in ./dist. Usage: scripts/bundle.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
VERSION="${VERSION:-0.1.0}"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/HostDeck"
APP="dist/HostDeck.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/HostDeck"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/Acknowledgements.txt "$APP/Contents/Resources/Acknowledgements.txt"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>HostDeck</string>
  <key>CFBundleDisplayName</key><string>HostDeck</string>
  <key>CFBundleIdentifier</key><string>app.hostdeck.HostDeck</string>
  <key>CFBundleExecutable</key><string>HostDeck</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>HostDeck connects to your computers and checks which ones are online.</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
</dict></plist>
PLIST
# Copy FreeRDP (vendor/freerdp) and the Homebrew libraries it needs into the app, so it runs anywhere.
FW="$APP/Contents/Frameworks"
VENDOR="$PWD/vendor/freerdp/lib"
mkdir -p "$FW"
is_local() { [[ "$1" == /usr/local/* || "$1" == /opt/homebrew/* || "$1" == "$VENDOR"/* ]]; }
copy_deps() {  # $1 = binary already inside the app
    otool -L "$1" | /usr/bin/tail -n +2 | awk '{print $1}' | while read -r dep; do
        local real="$dep"
        [[ "$dep" == @rpath/* ]] && real="$(ls "$VENDOR/${dep#@rpath/}" /usr/local/lib/"${dep#@rpath/}" /opt/homebrew/lib/"${dep#@rpath/}" 2>/dev/null | /usr/bin/head -n 1 || true)"
        is_local "$real" || continue
        local name; name="$(basename "$dep")"
        [[ "$dep" == "@rpath/$name" ]] || install_name_tool -change "$dep" "@rpath/$name" "$1" 2>/dev/null
        if [ ! -f "$FW/$name" ]; then
            cp -L "$real" "$FW/$name"; chmod u+w "$FW/$name"
            install_name_tool -id "@rpath/$name" "$FW/$name" 2>/dev/null
            install_name_tool -add_rpath "@loader_path" "$FW/$name" 2>/dev/null || true
            copy_deps "$FW/$name"
        fi
    done
}
# Drop the build-time rpath to vendor/ and look in Contents/Frameworks instead.
install_name_tool -delete_rpath "$VENDOR" "$APP/Contents/MacOS/HostDeck" 2>/dev/null || true
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/HostDeck" 2>/dev/null || true
copy_deps "$APP/Contents/MacOS/HostDeck"
# Anything still pointing outside the app would break on other Macs
if find "$APP" -type f \( -name '*.dylib' -o -perm -u+x \) -exec otool -L {} \; 2>/dev/null | grep -E '^\s+(/usr/local|/opt/homebrew|/Users)/'; then
    echo "error: the app still links libraries outside itself (above)" >&2; exit 1
fi
# Every @rpath library any binary needs must be in Contents/Frameworks (a dev Mac may hide a missing one).
missing=$(find "$APP" -type f \( -name '*.dylib' -o -perm -u+x \) -exec otool -L {} \; 2>/dev/null \
    | awk '/^\t@rpath\//{sub("@rpath/","",$1); print $1}' | sort -u | while read -r lib; do [ -f "$FW/$lib" ] || echo "$lib"; done)
if [ -n "$missing" ]; then echo "error: libraries missing from the app: $missing" >&2; exit 1; fi
if otool -l "$APP/Contents/MacOS/HostDeck" | grep -A2 LC_RPATH | grep -E 'path (/usr/local|/opt/homebrew|/Users)'; then
    echo "error: the app still has a build-machine rpath (above)" >&2; exit 1
fi
# Signing: a Developer ID (SIGN_ID) for public notarized releases; otherwise the fixed local certificate
# from scripts/make-signing-cert.sh if it exists (so Keychain "Always Allow" survives rebuilds); else ad-hoc.
LOCAL="$HOME/.hostdeck-signing"
if [ -n "${SIGN_ID:-}" ]; then
    TS=--timestamp; RUNTIME=(--options runtime); ID="$SIGN_ID"
else
    TS=--timestamp=none; RUNTIME=(); ID=-
    if [ -f "$LOCAL/signing.keychain-db" ]; then
        security unlock-keychain -p "$(cat "$LOCAL/password")" "$LOCAL/signing.keychain-db"
        # codesign only finds identities in the search list: add the signing keychain for this run, then restore.
        OLD_KCS=$(security list-keychains -d user | tr -d '"')
        trap 'security list-keychains -d user -s $OLD_KCS' EXIT
        security list-keychains -d user -s $OLD_KCS "$LOCAL/signing.keychain-db"
        ID=$(cat "$LOCAL/sha1")
    fi
fi
# Hardened runtime only with a real Developer ID: without a team ID it refuses to load the bundled libraries.
find "$FW" -name '*.dylib' -exec codesign --force "$TS" ${RUNTIME[@]+"${RUNTIME[@]}"} --sign "$ID" {} \;
codesign --force "$TS" --sign "$ID" ${RUNTIME[@]+"${RUNTIME[@]}"} "$APP"
echo "Built $APP"
