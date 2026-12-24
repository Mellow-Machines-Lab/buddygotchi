#!/bin/sh
# `make dev`: the debug app on a folder of its own. Builds the app, with
# the page of its body on the screen beside it (Boop's body when onboarding
# or Settings makes it so), then runs the app here, printing everything.
# Ctrl-C quits it. With TOOLS=1, what watches it opens too: the studio's
# server in the background and the Character Studio, and the live dashboard
# in a Terminal window of its own, all stopped with the app.
#
# The app starts on its board, over Bluetooth, until its body on the screen
# is chosen, so the owner runs this from their own terminal, not an agent's.
# Its folder isn't the everyday Boop's:
# it registers a hook socket of its own, so it hears the real agents too,
# keeps a speech key of its own in the Keychain, changes the hooks only when
# asked to in its Settings, and never the login item.
#
#   FRESH=1   start the folder afresh, its speech key with it: onboarding again
#   TOOLS=1   open the Character Studio and the live dashboard beside it
set -eu
cd "$(dirname "$0")/../.."

STATE="$HOME/Library/Application Support/Boop-dev"
# The Keychain entry of a Boop on that folder (Keychain.account(for:)).
KEY_ACCOUNT=dev-Boop-dev
PORT=8206
SIM_URL="http://127.0.0.1:$PORT"

if [ -n "${FRESH:-}" ]; then
  echo "dev: starting $STATE afresh"
  rm -rf "$STATE"
  security delete-generic-password -s com.boopcomputer.boop -a "$KEY_ACCOUNT" >/dev/null 2>&1 || true
fi

if pgrep -x Boop >/dev/null; then
  echo "dev: another Boop is running. Only one can have the board over Bluetooth:"
  echo "     put this one on your screen (Settings, More, Boop on this Mac), or quit the other one."
fi

make -s -C internal app

# The studio's server, left alone when one is already running (make demo's,
# or another make dev's).
SIM_PID=
if [ -z "${TOOLS:-}" ]; then
  exec .build/debug/Boop --debug --state-dir "$STATE"
fi
if curl -s -o /dev/null "$SIM_URL/characters/studio/"; then
  echo "dev: a studio server is already running at $SIM_URL; using it"
else
  python3 simulator/web/serve.py --port "$PORT" &
  SIM_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do curl -s -o /dev/null "$SIM_URL/characters/studio/" && break; sleep 0.5; done
fi
curl -s -o /dev/null "$SIM_URL/characters/studio/" && open "$SIM_URL/characters/studio/"

DASH="internal/tools/boopctl dash --state-dir '$STATE'"
osascript -e "tell application \"Terminal\" to do script \"cd '$PWD' && $DASH\"" >/dev/null

cleanup() {
  [ -n "$SIM_PID" ] && kill "$SIM_PID" 2>/dev/null
  pkill -f "boopctl_lib dash --state-dir $STATE" 2>/dev/null
  true
}
trap cleanup EXIT INT TERM

.build/debug/Boop --debug --state-dir "$STATE"
