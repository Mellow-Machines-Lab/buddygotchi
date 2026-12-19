#!/bin/sh
# Builds the simulator for a browser into simulator/web/dist/: the board's
# core as WebAssembly (boop-sim.js, boop-sim.wasm) from the same sources
# PlatformIO's native env builds (firmware/tools/wasm.sh), and beside it
# the page's script, the local page and the page Boop's body on the
# screen shows (desk.html). Needs Emscripten (`brew install
# emscripten`) and the staged character pack (`python3
# characters/charactergen.py --stage`, which make does).
set -eu
cd "$(dirname "$0")/../.."

OUT=simulator/web/dist
mkdir -p "$OUT"
firmware/tools/wasm.sh "$OUT/boop-sim.js" \
    -Isimulator/core simulator/core/board.cpp simulator/core/web.cpp -sEXPORT_ES6
cp simulator/web/boop-simulator.js simulator/web/index.html simulator/web/desk.html simulator/web/crew.js simulator/web/crew-agenda.js simulator/web/crew-focus.js simulator/web/crew-row.js simulator/web/crew-auto.js simulator/web/crew-motion.js simulator/web/crew-keys.js simulator/web/crew-voices.js "$OUT/"
python3 characters/boop/tools/voicegen/work.py "$OUT"
python3 characters/boop/tools/voicegen/notifications.py "$OUT"
cp characters/boop/design/slime-blob/sound/sfx.js "$OUT/crew-sfx.js"
node simulator/web/crew-art.mjs "$OUT"
cp firmware/assets/CJK-OFL.txt "$OUT/"
ls -l "$OUT"
