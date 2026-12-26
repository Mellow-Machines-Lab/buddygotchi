#!/bin/sh
# `make dev`: the debug app on a folder of its own. Builds the app, puts it
# together as Boop Dev.app the way the release is (app/tools/assemble.sh),
# opens it as macOS opens any app, and prints everything it logs here.
# Ctrl-C quits it. With TOOLS=1, what watches it opens too: the studio's
# server in the background and the Character Studio, and the live dashboard
# in a Terminal window of its own, all stopped with the app.
#
# Opened, not run: macOS gives a program run from a terminal the terminal's
# permissions, and asks for the calendar or the microphone in the
# terminal's name. Boop Dev has its own. macOS keeps them from one build to
# the next only when the same certificate signs each, so it's signed by the
# one named "Boop Dev" in your keychain (`make -C internal dev-cert`
# makes it). With none it's signed ad hoc, and macOS asks again after a
# rebuild.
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
  echo "     put this one on your screen (Settings, More, Boop on your screen), or quit the other one."
fi

make -s -C internal app
APP="$PWD/.build/Boop Dev.app"
IDENTITY=-
if security find-identity -p codesigning 2>/dev/null | grep -q '"Boop Dev"'; then
  IDENTITY="Boop Dev"
else
  echo "dev: no \"Boop Dev\" certificate, so macOS asks for Boop's permissions again after a rebuild."
  echo "     To make one, once on this Mac: make -C internal dev-cert"
fi
SIGN_IDENTITY=$IDENTITY internal/tools/dev-app.sh "$APP"

# Opens the app and waits for it to quit, with what it prints here. It gets
# your shell's variables, but the PATH an app opened from the Finder has.
# Ctrl-C, or closing the terminal, quits it as its menu's Quit does.
run_app() {
  out=$(tty) || out=/dev/null
  PATH=/usr/bin:/bin:/usr/sbin:/sbin open -n -W --stdout "$out" --stderr "$out" "$APP" \
    --args --debug --state-dir "$STATE" &
  wait $! || true
}
quit_app() {
  # Asked again until it's gone: one that's only starting misses the first.
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    pkill -TERM -f "^$APP/Contents/MacOS/Boop " 2>/dev/null || return 0
    sleep 0.3
  done
  echo "dev: Boop Dev is still running; quit it from its menu." >&2
}

# The studio's server, left alone when one is already running (make demo's,
# or another make dev's).
SIM_PID=
if [ -z "${TOOLS:-}" ]; then
  trap quit_app EXIT
  trap 'exit 130' INT TERM HUP
  run_app
  exit 0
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
  quit_app
  [ -n "$SIM_PID" ] && kill "$SIM_PID" 2>/dev/null
  pkill -f "boopctl_lib dash --state-dir $STATE" 2>/dev/null
  true
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

run_app
