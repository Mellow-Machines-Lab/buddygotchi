#!/bin/sh
# Builds Boop.app, the app as it ships: a release build for Apple silicon
# and Intel, with agent-hook and boop-cards beside the binary (where the
# app copies them from), the character packs, the icon, each board's firmware (which
# the app updates a board with, firmware/tools/package.py) and the page of
# Boop's body on the screen, for anyone without a board
# (app/tools/simulator.sh), in Resources,
# the Info.plist with the version from VERSION and a build number, signed
# with the hardened runtime, once the binary is checked to open on macOS 14.
#   app/tools/bundle.sh            (or `make bundle` from the repo root)
# SIGN_IDENTITY is who signs it: "-", ad hoc, by default, which runs on
# this Mac only; a Developer ID's name, once there is one, for others.
# For an upgrade, set UPDATE_FROM to the existing, separately installed
# Boop.app. Check signature continuity before replacing that installation.
# BUNDLE_OUT is where it goes, .build/Boop.app by default.
# It needs Emscripten (`brew install emscripten`), for the popover's face
# and the body on the screen, which are the board's firmware.
# The build number is the commit count, which only goes up, so a clone
# made with --depth gets a wrong one: CI needs the whole history.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"
identity=${SIGN_IDENTITY:--}
app=${BUNDLE_OUT:-.build/Boop.app}
if [ -n "${UPDATE_FROM:-}" ]; then
  [ -d "$UPDATE_FROM" ] && ! [ "$UPDATE_FROM" -ef "$app" ] || {
    echo "bundle: UPDATE_FROM must point to a separate installed app" >&2
    exit 1
  }
fi

python3 characters/charactergen.py --stage
# The face the popover shows: the board's firmware as WebAssembly, built here.
firmware/tools/mirror.sh --need
build="swift build -c release --arch arm64 --arch x86_64"
$build --product Boop
$build --product agent-hook
$build --product boop-cards
bin=$($build --show-bin-path)
packs=$(find "$bin/Boop_Boop.bundle" -maxdepth 3 -type d -name packs | head -1)
[ -n "$packs" ] || { echo "bundle: no packs in $bin/Boop_Boop.bundle" >&2; exit 1; }
# The board's firmware, with the same character pack.
boards=amoled206
for board in $boards; do
  firmware/tools/pio.sh run -e "$board"
done

version=$(tr -d '[:space:]' < VERSION)
number=$(git rev-list --count HEAD)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Boop" "$bin/agent-hook" "$bin/boop-cards" "$app/Contents/MacOS/"
# Boop opens on macOS 14, and Apple Intelligence's prompt labels need 26:
# FoundationModels must be linked weak, or macOS 14 and 15 won't start the app.
for arch in arm64 x86_64; do
  loads=$(otool -arch "$arch" -l "$app/Contents/MacOS/Boop")
  printf '%s\n' "$loads" | grep -B2 'name .*/FoundationModels\.framework/' | grep -q 'cmd LC_LOAD_WEAK_DYLIB' \
    || { echo "bundle: $arch: FoundationModels isn't linked weak" >&2; exit 1; }
  printf '%s\n' "$loads" | grep -A3 'cmd LC_BUILD_VERSION' | grep -q 'minos 14\.0$' \
    || { echo "bundle: $arch: the minimum macOS isn't 14.0" >&2; exit 1; }
done
cp -R "$packs" "$app/Contents/Resources/packs"
cp app/Boop/AppIcon.icns firmware/assets/CJK-OFL.txt "$app/Contents/Resources/"
for board in $boards; do python3 firmware/tools/package.py "$board" "$app/Contents/Resources/firmware"; done
# Boop's body on the screen: its page.
app/tools/simulator.sh --need "$app/Contents/Resources/simulator"
plist="$app/Contents/Info.plist"
cp app/Boop/Info.plist "$plist"
plutil -insert CFBundleShortVersionString -string "$version" "$plist"
plutil -insert CFBundleVersion -string "$number" "$plist"
plutil -insert CFBundleIconFile -string AppIcon "$plist"

# Inside out: the helper first, then the app, which seals it in.
# Ad hoc signatures can't have a secure timestamp; a Developer ID's must.
stamp=--timestamp
[ "$identity" = - ] && stamp=--timestamp=none
for helper in agent-hook boop-cards; do
  codesign --force --options runtime $stamp --sign "$identity" "$app/Contents/MacOS/$helper"
done
codesign --force --options runtime $stamp --sign "$identity" --entitlements app/Boop/Boop.entitlements "$app"
codesign --verify --strict --deep "$app"
if [ -n "${UPDATE_FROM:-}" ]; then
  sh app/tools/check-update-signature.sh "$UPDATE_FROM" "$app"
fi
echo "bundle: $app, Boop $version ($number), signed by ${identity}"
