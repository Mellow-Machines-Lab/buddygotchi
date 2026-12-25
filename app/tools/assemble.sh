#!/bin/sh
# Puts a built Boop together as a Mac app and signs it: the one layout of
# the app that ships (bundle.sh) and of `make dev`'s Boop Dev
# (internal/tools/dev.sh), so what you test is what goes out. agent-hook and
# boop-cards go beside the binary (where the app copies them from), and
# the character pack, the icon and the page of Boop's body on the screen
# (simulator.sh) in Resources. The Info.plist has the version from VERSION and a build
# number, the commit count, which only goes up. Signed with the hardened
# runtime and Boop.entitlements.
#   app/tools/assemble.sh BIN APP [RESOURCE…]
# BIN is the build's folder. Each RESOURCE is copied into Resources.
# SIGN_IDENTITY is who signs it, "-", ad hoc, by default.
# APP_NAME and APP_ID are another name and bundle ID than Boop's.
# NO_TIMESTAMP=1 asks Apple for no timestamp, which only a Developer ID needs.
# PAGE_OPTIONAL=1 goes on without Emscripten, with no body on the screen.
set -eu
cd "$(dirname "$0")/../.."
bin=$1 app=$2
shift 2
identity=${SIGN_IDENTITY:--}
pack=$(find "$bin/Boop_Boop.bundle" -maxdepth 3 -type d -name pack | head -1)
[ -n "$pack" ] || { echo "assemble: no character pack in $bin/Boop_Boop.bundle" >&2; exit 1; }

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Boop" "$bin/agent-hook" "$bin/boop-cards" "$app/Contents/MacOS/"
cp -R "$pack" "$app/Contents/Resources/pack"
cp app/Boop/AppIcon.icns firmware/assets/CJK-OFL.txt "$app/Contents/Resources/"
for resource in "$@"; do cp -R "$resource" "$app/Contents/Resources/"; done
if [ -n "${PAGE_OPTIONAL:-}" ]; then
  app/tools/simulator.sh "$app/Contents/Resources/simulator"
else
  app/tools/simulator.sh --need "$app/Contents/Resources/simulator"
fi
plist="$app/Contents/Info.plist"
cp app/Boop/Info.plist "$plist"
plutil -insert CFBundleShortVersionString -string "$(tr -d '[:space:]' < VERSION)" "$plist"
plutil -insert CFBundleVersion -string "$(git rev-list --count HEAD)" "$plist"
plutil -insert CFBundleIconFile -string AppIcon "$plist"
[ -z "${APP_NAME:-}" ] || plutil -replace CFBundleName -string "$APP_NAME" "$plist"
[ -z "${APP_ID:-}" ] || plutil -replace CFBundleIdentifier -string "$APP_ID" "$plist"

# Inside out: the helpers first, then the app, which seals them in.
# Ad hoc signatures can't have a secure timestamp; a Developer ID's must.
stamp=--timestamp
if [ "$identity" = - ] || [ -n "${NO_TIMESTAMP:-}" ]; then stamp=--timestamp=none; fi
for helper in agent-hook boop-cards; do
  codesign --force --options runtime $stamp --sign "$identity" "$app/Contents/MacOS/$helper"
done
codesign --force --options runtime $stamp --sign "$identity" --entitlements app/Boop/Boop.entitlements "$app"
codesign --verify --strict --deep "$app"
