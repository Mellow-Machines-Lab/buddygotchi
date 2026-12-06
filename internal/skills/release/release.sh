#!/bin/sh
# Makes a release someone can run without building: Boop.app in a zip, and
# a kit for a new board (the whole firmware, linkkit-flash to write it, a
# script to double-click, and the voice file for the card), in .build/release/.
#   internal/skills/release/release.sh             build both zips
#   internal/skills/release/release.sh --publish   then tag vVERSION and make the GitHub release
# The version is VERSION's. Signed ad hoc unless SIGN_IDENTITY names a
# Developer ID (app/tools/bundle.sh), so whoever downloads it allows it
# once in System Settings; the release's notes say how. --publish needs a
# clean checkout whose HEAD is on origin/main, and `gh` signed in.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
here="$root/internal/skills/release"
cd "$root"
publish=
[ "${1:-}" = --publish ] && publish=1
version=$(tr -d '[:space:]' < VERSION)
tag="v$version"
identity=${SIGN_IDENTITY:--}
env=amoled206

if [ -n "$publish" ]; then
  [ -z "$(git status --porcelain)" ] || { echo "release: commit or stash first; the checkout isn't clean" >&2; exit 1; }
  git fetch -q origin main
  git merge-base --is-ancestor HEAD origin/main || { echo "release: HEAD isn't on origin/main; push it first" >&2; exit 1; }
  if git ls-remote --exit-code --tags origin "$tag" >/dev/null; then
    echo "release: $tag is already released; raise VERSION first" >&2; exit 1
  fi
fi

# The app, and with it the board's firmware (the bootloader and partition
# table too, in firmware/.pio/build).
git submodule update --init --recursive
BUNDLE_OUT=.build/Boop.app SIGN_IDENTITY="$identity" app/tools/bundle.sh
build="swift build -c release --arch arm64 --arch x86_64 --package-path linkkit"
$build --product linkkit-flash

out=.build/release
kit="$out/Boop-board-$version"
rm -rf "$out"
mkdir -p "$kit/firmware" "$kit/card/boop"
ditto -c -k --keepParent .build/Boop.app "$out/Boop-$version.zip"

packed=.build/Boop.app/Contents/Resources/firmware/$env
cp firmware/.pio/build/$env/bootloader.bin firmware/.pio/build/$env/partitions.bin \
   "$packed/boot_app0.bin" "$packed/firmware.bin" "$kit/firmware/"
cp "$($build --show-bin-path)/linkkit-flash" "$kit/"
stamp=--timestamp
[ "$identity" = - ] && stamp=--timestamp=none
codesign --force --options runtime $stamp --sign "$identity" "$kit/linkkit-flash"
cp "$here/Flash Boop.command" "$kit/"
chmod +x "$kit/Flash Boop.command"
cp "$(python3 characters/charactergen.py --which)/voice/voice.bin" "$kit/card/boop/voice.bin"
ditto -c -k --keepParent "$kit" "$kit.zip"
rm -rf "$kit"
echo "release: Boop $version in $out:"
ls -lh "$out"

if [ -n "$publish" ]; then
  git tag "$tag"
  git push origin "$tag"
  gh release create "$tag" "$out/Boop-$version.zip" "$out/Boop-board-$version.zip" \
    --title "Boop $version" --notes-file "$here/notes.md"
fi
