#!/bin/sh
# Builds a board with no hardware (src/board/hosted/) to WebAssembly with
# Emscripten: the hosted board and the firmware's portable code it runs,
# as platformio.ini's [hosted] lists them for the native env too,
# LinkKit's device library, ArduinoJson and the staged character pack's
# firmware (`python3 characters/charactergen.py --stage`),
# with an entry's own sources and flags beside them. The Mac's mirror of
# the board (tools/mirror.sh) and the simulator's page
# (simulator/web/build.sh) build with it. Needs Emscripten
# (`brew install emscripten`).
#
#   firmware/tools/wasm.sh OUT.js EM++ARG...
#
#   EM++ARG        the entry's sources and flags: its exports, the module's shape
set -eu
cd "$(dirname "$0")/../.."

OUT=$1
shift
command -v em++ >/dev/null || { echo "wasm: no em++ here. Install Emscripten: brew install emscripten" >&2; exit 1; }

# The pack's firmware as staging makes it (moods.h, rig_tables.h, its faces).
FW=.character-build/firmware
PACKSRC=$(find "$FW/src" -name '*.cpp')
# The hosted board and the portable code it runs, as the native env builds them.
HOSTED=$(python3 - firmware/platformio.ini <<'EOF'
import configparser, re, sys
ini = configparser.ConfigParser(interpolation=None, inline_comment_prefixes=(";",))
ini.read(sys.argv[1])
print(" ".join("firmware/src/" + d for d in re.findall(r"\+<([^>]*)>", ini["hosted"]["src_filter"])))
EOF
)
# ArduinoJson, which the firmware and LinkKit's device library use, as
# PlatformIO fetched it for the native env.
JSON=firmware/.pio/libdeps/native/ArduinoJson/src
[ -d "$JSON" ] || firmware/tools/pio.sh pkg install -e native >/dev/null

# In one order, so a build from the same sources is the same, byte for byte.
# shellcheck disable=SC2086
SOURCES=$( (find $HOSTED linkkit/device/src -name '*.cpp'; echo "$PACKSRC") | LC_ALL=C sort)
# shellcheck disable=SC2086
em++ -std=c++17 -O2 \
    -Ifirmware/src -Ifirmware/assets -I"$FW/include" -I"$FW/src" -Ilinkkit/device/src -I"$JSON" \
    $SOURCES "$@" \
    -sMODULARIZE -sENVIRONMENT=web,node -sALLOW_MEMORY_GROWTH \
    -sEXPORTED_RUNTIME_METHODS=cwrap,HEAPU8,UTF8ToString --no-entry \
    -o "$OUT"
