# Boop v1. Run from the repo root. See README.md and internal/VERIFICATION.md.
# Only what the owner runs. The rest (the builds agents and tests use, the
# tests, the simulator's checks and the tools) is in internal/Makefile:
# make -C internal <target>.
.PHONY: dev bundle demo flash eval clean

# Importing a target that isn't a declared dependency is an error, not a
# warning, so app/ can't reach internal/ code (internal/README.md).
SWIFT_CHECK := --explicit-target-dependency-import-check error

# The debug app on a folder of its own (~/Library/Application Support/Boop-dev),
# opened as an app, Boop Dev, laid out and signed as the release is
# (internal/tools/dev.sh). TOOLS=1 opens the studio's matrix and the live
# dashboard beside it. It uses Bluetooth once a board is connected, so the
# owner runs this; Settings' "Boop on this Mac", under More, switches to its
# body on the screen, the simulator, and back, and the choice is kept.
# FRESH=1 starts the folder afresh: onboarding again.
#   make dev            the app alone
#   make dev TOOLS=1    the app, the Character Studio and the dashboard
dev:
	internal/tools/dev.sh

# Boop.app, as it ships, in .build/Boop.app (app/tools/bundle.sh): a release
# build for Apple silicon and Intel, with the firmware for each board the
# pack has a face for, to update them with, signed ad hoc until
# there's a Developer ID (SIGN_IDENTITY=…). BUNDLE_OUT puts it elsewhere.
# Open it to run it; that's Bluetooth, so the owner's, until its body on
# the screen is chosen. Needs Emscripten.
bundle:
	app/tools/bundle.sh

# The demos (characters/DEMOS.md). With no NAME, it asks which demo and
# where it plays (simulator/tools/demos.py). NAME plays one in the
# simulator's page from its recording, at once; NAME=all every one, one
# after another. BOARD=usb:SOCKET plays it on a board.
demo:
	@simulator/tools/demos.py $(if $(NAME),play $(NAME) $(if $(BOARD),--board $(BOARD)))

# The harness eval scenarios (internal/EVALS.md) with the rules brain: no key,
# no network. While developing, run .build/debug/boopdev eval --only TEXT.
# Builds boopdev alone, with the pack staged, not the rest of
# `make -C internal build`.
eval:
	python3 characters/charactergen.py --stage
	swift build $(SWIFT_CHECK) --product boopdev
	.build/debug/boopdev eval

# Build and upload over USB (auto-reset, no BOOT press), to the board
# plugged in; BOOP_PORT picks one when there are two (firmware/tools/flash.sh,
# firmware/README.md).
flash:
	firmware/tools/flash.sh

# Every build's output, so the next build starts from nothing: the Swift
# package's and each package's own (their tests' builds), PlatformIO's
# (LinkKit's device library's own project too), the staged character pack
# and its voice file, the tests' generated runner and the simulator's page, its recorded demos
# with it. Keeps the tools' venv and PlatformIO's own packages
# (firmware/.platformio-core), which are installs, not build output.
clean:
	rm -rf .build agent-hooks/.build mellowharness/.build linkkit/.build \
	  firmware/.pio linkkit/device/.pio .character-build characters/boop/voice \
	  internal/app/Tests/GeneratedTestRunner.swift simulator/web/dist
