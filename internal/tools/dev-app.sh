#!/bin/sh
# Boop Dev.app from the debug build (`make -C internal app` first), put
# together as the release is, under a name and a bundle ID of its own, so
# macOS keeps its permissions apart from your everyday Boop's. It carries no
# firmware: a debug build never offers to update your board.
#   internal/tools/dev-app.sh [APP]     .build/Boop Dev.app by default
# SIGN_IDENTITY signs it, ad hoc by default.
set -eu
cd "$(dirname "$0")/../.."
APP_NAME="Boop Dev" APP_ID=com.boopcomputer.boop.dev NO_TIMESTAMP=1 PAGE_OPTIONAL=1 \
  app/tools/assemble.sh .build/debug "${1:-.build/Boop Dev.app}"
