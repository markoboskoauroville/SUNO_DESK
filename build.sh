#!/bin/sh
# Suno Desk: built ONLY by GitHub Actions (.github/workflows/build.yml, MANTRA_MANIFEST compile-on-github.md).
# Never run on the Mac. The Mac installs the release (TAKEOVER.md, Install).
# v2: the embedded Chromium (CEF). CEF_ROOT = the CEF distribution with build/libcef_dll_wrapper (cef/fetch_cef.sh on the
# runner). Bundle and signing as cef/build_cef_app.sh (the lab that proved it, 14.12.2026).
set -e
cd "$(dirname "$0")"
: "${CEF_ROOT:?CEF_ROOT not set}"
APP_NAME="Suno Desk"
BUNDLE_ID="community.auroville.sunodesk.mac"
S="${SIGN:-Mantra Apps}"
V=$(sed -n 's/^let VERSION = \([0-9]*\)/\1/p' app/App.swift)
TARGET=arm64-apple-macos12.0
OUT=build
APP="$OUT/$APP_NAME.app"
C="$APP/Contents"
WRAP="$CEF_ROOT/build/libcef_dll_wrapper/libcef_dll_wrapper.a"
FW="Chromium Embedded Framework.framework"
rm -rf "$OUT"
mkdir -p "$C/MacOS" "$C/Frameworks" "$C/Resources" "$OUT/obj" "$OUT/AppIcon.iconset"
./tools/check_one_title.sh
# 1. the ObjC++ bridge
clang++ -target $TARGET -std=c++20 -O2 -fno-rtti -fobjc-arc -DNDEBUG -I"$CEF_ROOT" -Icef/bridge \
  -c cef/bridge/CEFBridge.mm -o "$OUT/obj/CEFBridge.o"
# 2. the app (main.swift starts Chromium), linked with the bridge and the wrapper; the framework loads at run time
swiftc -O -swift-version 5 -target $TARGET -import-objc-header cef/bridge/CEFBridge.h app/*.swift \
  "$OUT/obj/CEFBridge.o" "$WRAP" -lc++ -framework AppKit -framework SwiftUI -framework AVFoundation -framework WebKit \
  -o "$C/MacOS/$APP_NAME"
# 3. the helper executable
clang++ -target $TARGET -std=c++20 -O2 -fno-rtti -DNDEBUG -I"$CEF_ROOT" \
  cef/bridge/process_helper.cc "$WRAP" -framework AppKit -o "$OUT/obj/helper"
# 4. the icon: Suno's own (Marko, 14.12.2026: "it should be the icon of Suno"), fetched here on the runner at build time so
# the logo never sits in the repository; the drawn icon (tools/make_icon.swift) if suno.com does not answer
if curl -sfL -A "Mozilla/5.0 (Macintosh)" -o "$OUT/suno_512.png" https://cdn-o.suno.com/favicon-512x512.png \
   && sips -g pixelWidth "$OUT/suno_512.png" | grep -q 512; then
  sips -z 1024 1024 "$OUT/suno_512.png" --out "$OUT/icon_1024.png" >/dev/null; echo "icon: Suno's own"
else
  swift tools/make_icon.swift "$OUT/icon_1024.png"; echo "icon: drawn (suno.com did not answer)"
fi
for s in 16 32 128 256 512; do
  sips -z $s $s "$OUT/icon_1024.png" --out "$OUT/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); sips -z $d $d "$OUT/icon_1024.png" --out "$OUT/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$OUT/AppIcon.iconset" -o "$C/Resources/AppIcon.icns"
# 5. bundle: framework, five helper apps, Info.plists
ditto "$CEF_ROOT/Release/$FW" "$C/Frameworks/$FW"
sed -e "s/__NAME__/$APP_NAME/g" -e "s/__ID__/$BUNDLE_ID/g" -e "s/__VERSION__/$V/g" Info.plist > "$C/Info.plist"
for kind in "" GPU Renderer Plugin Alerts; do
  if [ -z "$kind" ]; then HN="$APP_NAME Helper"; HID="$BUNDLE_ID.helper"
  else HN="$APP_NAME Helper ($kind)"; HID="$BUNDLE_ID.helper.$(echo "$kind" | tr 'A-Z' 'a-z')"; fi
  H="$C/Frameworks/$HN.app/Contents"
  mkdir -p "$H/MacOS"
  cp "$OUT/obj/helper" "$H/MacOS/$HN"
  sed -e "s/__NAME__/$HN/g" -e "s/__ID__/$HID/g" -e "s/__VERSION__/$V/g" cef/plist/helper-Info.plist > "$H/Info.plist"
done
# 6. sign inside-out
for d in "$C/Frameworks/$FW/Libraries/"*.dylib; do [ -f "$d" ] && codesign --force -s "$S" "$d"; done
codesign --force -s "$S" "$C/Frameworks/$FW"
for h in "$C/Frameworks/"*Helper*.app; do codesign --force -s "$S" "$h"; done
codesign --force -s "$S" "$APP"
codesign --verify --deep --strict "$APP"
du -sh "$APP"
echo "built $APP (v$V)"
