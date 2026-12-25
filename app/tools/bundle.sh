#!/bin/sh
# Builds Boop.app, the app as it ships: a release build for Apple silicon
# and Intel, with each board's firmware (which the app updates a board
# with, firmware/tools/package.py), put together and signed by
# app/tools/assemble.sh, once the binary is checked to open on macOS 14.
#   app/tools/bundle.sh            (or `make bundle` from the repo root)
# SIGN_IDENTITY is who signs it: "-", ad hoc, by default, which runs on
# this Mac only; a Developer ID's name, once there is one, for others.
# BUNDLE_OUT is where it goes, .build/Boop.app by default.
# UPDATE_FROM, the Boop.app installed now, checks that the new one is signed
# by the same identity, so macOS keeps what you allowed Boop.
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
build="swift build -c release --arch arm64 --arch x86_64"
$build --product Boop
$build --product agent-hook
$build --product boop-cards
bin=$($build --show-bin-path)
# The board's firmware, with the same character pack.
boards=amoled206
for board in $boards; do
  firmware/tools/pio.sh run -e "$board"
done

# Boop opens on macOS 14.
for arch in arm64 x86_64; do
  loads=$(otool -arch "$arch" -l "$bin/Boop")
  printf '%s\n' "$loads" | grep -A3 'cmd LC_BUILD_VERSION' | grep -q 'minos 14\.0$' \
    || { echo "bundle: $arch: the minimum macOS isn't 14.0" >&2; exit 1; }
done
firmware=$(mktemp -d)
trap 'rm -rf "$firmware"' EXIT
for board in $boards; do python3 firmware/tools/package.py "$board" "$firmware/firmware"; done
SIGN_IDENTITY=$identity app/tools/assemble.sh "$bin" "$app" "$firmware/firmware"
[ -z "${UPDATE_FROM:-}" ] || app/tools/check-update-signature.sh "$UPDATE_FROM" "$app"
echo "bundle: $app, Boop $(tr -d '[:space:]' < VERSION), signed by ${identity}"
