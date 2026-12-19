#!/bin/sh
# Puts the page of Boop's body on the screen in DEST, for the app's window
# (app/Boop/BoardWindow.swift): the page (desk.html), the simulator's core
# and script from simulator/web/dist/, and the chosen pack's voice.
# Boop.app carries it in its Resources (bundle.sh); a debug build finds it
# beside its binary (.build/debug/simulator: `make -C internal build` and
# `app` put it there).
#
# The simulator's page is built first (simulator/web/build.sh) when it's
# missing or older than what it's built from, which needs Emscripten
# (`brew install emscripten`). With none here it warns, leaves no page and
# goes on, so the build works with a board only.
#   app/tools/simulator.sh DEST
#   app/tools/simulator.sh --need DEST   no Emscripten fails
#   app/tools/simulator.sh --need        only builds the page, when it's stale
set -eu
cd "$(dirname "$0")/../.."
need=
if [ "${1:-}" = --need ]; then need=1; shift; fi
dest=${1:-}
dist=simulator/web/dist
if [ ! -f "$dist/boop-sim.wasm" ] || [ ! -f "$dist/desk.html" ] || [ -n "$(find firmware/src firmware/assets simulator/core \
    linkkit/device/src .character-build simulator/web/boop-simulator.js simulator/web/index.html \
    simulator/web/build.sh firmware/tools/wasm.sh -newer "$dist/boop-sim.wasm" -type f 2>/dev/null | head -1)" ]; then
  if ! command -v emcc >/dev/null; then
    if [ -n "$need" ]; then
      echo "simulator: Boop's body on the screen needs building and there's no emcc here: brew install emscripten" >&2; exit 1
    fi
    echo "simulator: no emcc here, so this build has no body on the screen, only a board: brew install emscripten" >&2
    [ -z "$dest" ] || rm -rf "$dest"
    exit 0
  fi
  simulator/web/build.sh >/dev/null
fi
if [ ! -f "$dist/crew-faces.json" ] || [ ! -f "$dist/crew.png" ] ||
   [ simulator/web/crew-art.mjs -nt "$dist/crew-faces.json" ] ||
   [ simulator/web/crew-motion.js -nt "$dist/crew-faces.json" ] ||
   [ "$dist/boop-sim.wasm" -nt "$dist/crew-faces.json" ] ||
   ! node -e 'const fs = require("node:fs"), p = process.argv[1]
     for (const face of JSON.parse(fs.readFileSync(p+"/crew-faces.json")))
       if (!fs.existsSync(p+"/crew-"+face+".png")) process.exit(1)' "$dist"; then
  node simulator/web/crew-art.mjs "$dist"
fi
cp simulator/web/desk.html simulator/web/crew.js simulator/web/crew-agenda.js simulator/web/crew-focus.js simulator/web/crew-row.js simulator/web/crew-auto.js simulator/web/crew-motion.js simulator/web/crew-keys.js simulator/web/crew-voices.js "$dist/"
python3 characters/boop/tools/voicegen/work.py "$dist"
python3 characters/boop/tools/voicegen/notifications.py "$dist"
cp characters/boop/design/slime-blob/sound/sfx.js "$dist/crew-sfx.js"
[ -n "$dest" ] || exit 0
mkdir -p "$dest"
cp "$dist/desk.html" "$dist/crew.js" "$dist/crew-agenda.js" "$dist/crew-focus.js" "$dist/crew-row.js" "$dist/crew-auto.js" "$dist/crew-motion.js" "$dist/crew-keys.js" "$dist/crew-sfx.js" "$dist/crew-faces.json" "$dist/crew.png" \
   "$dist/crew-voices.js" "$dist/work.bin" "$dist/work.json" "$dist/notifications.bin" "$dist/notifications.json" \
   "$dist"/crew-*.png "$dist/boop-simulator.js" "$dist/boop-sim.js" "$dist/boop-sim.wasm" "$dest/"
pack=$(python3 characters/charactergen.py --which)
rm -f "$dest/voice.bin"
[ -f "$pack/voice/voice.bin" ] && cp "$pack/voice/voice.bin" "$dest/voice.bin"
exit 0
