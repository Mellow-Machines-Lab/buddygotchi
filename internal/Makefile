# Boop's agent tooling: the builds agents and tests use, the tests, the
# simulator's checks and the device tools. The owner needn't read it. Run
# them as `make -C internal <target>` from the repo root. Every recipe runs
# from the repo root, so the paths below are the same as in the root
# Makefile. See internal/VERIFICATION.md §2.
.PHONY: build app simulator check quick boards test tools fw fw-test sim sim-test mirror body demos e2e tools-test

ROOT := $(abspath ..)
PIO := firmware/tools/pio.sh

# The whole package in one `swift build`: the Mac app, boopdev and the
# BoopTests runner, whose main is generated first; then agent-hooks' hook
# client, agent-hook, which the app copies from next to it, and LinkKit's USB
# bridge, linkkit-bridge, and its flasher, linkkit-flash (linkkit/README.md).
# SWIFT_CHECK makes importing a target that isn't a declared dependency an
# error, not a warning, so app/ can't reach internal/ code (internal/README.md).
# `test` runs this target, then the tests. Both targets first stage the
# chosen character pack for the app to bundle (characters/charactergen.py
# --stage, characters/CHARACTER.md §2), and last put the page of Boop's
# body on the screen beside the app (app/tools/simulator.sh).
SWIFT_CHECK := --explicit-target-dependency-import-check error
build:
	cd $(ROOT) && python3 characters/charactergen.py --stage
	cd $(ROOT) && firmware/tools/mirror.sh --if-stale
	cd $(ROOT) && python3 internal/app/tools/gen-test-runner.py
	cd $(ROOT) && swift build $(SWIFT_CHECK)
	cd $(ROOT) && for product in agent-hook linkkit-bridge linkkit-flash boop-cards; do \
	  swift build $(SWIFT_CHECK) --product $$product || exit 1; \
	done
	cd $(ROOT) && app/tools/simulator.sh .build/debug/simulator

# The Mac app, the agent-hook it copies from next to it and boopdev, without
# the tests' generated runner, which is most of `build`'s time after a
# change to what BoopKit declares. The root `make dev` builds with it.
app:
	cd $(ROOT) && python3 characters/charactergen.py --stage
	cd $(ROOT) && firmware/tools/mirror.sh --if-stale
	cd $(ROOT) && swift build $(SWIFT_CHECK) --product Boop
	cd $(ROOT) && swift build $(SWIFT_CHECK) --product agent-hook
	cd $(ROOT) && swift build $(SWIFT_CHECK) --product boop-cards  # with agent-hook, what Settings' Repair puts in place
	cd $(ROOT) && swift build $(SWIFT_CHECK) --product boopdev  # the doctor skill checks the hooks with it
	cd $(ROOT) && app/tools/simulator.sh .build/debug/simulator

# The board in a browser on this Mac, alone (simulator/README.md): the
# firmware's own code built to WebAssembly, the page that is its screen,
# finger, speaker and card, and its USB as a bridge's socket for the Mac app
# and the tools. Needs Emscripten (brew install emscripten). No Bluetooth,
# so agents may run it; the owner's `make dev` starts one beside the app.
simulator:
	cd $(ROOT) && python3 characters/charactergen.py --stage
	cd $(ROOT) && simulator/web/build.sh
	cd $(ROOT) && python3 simulator/web/serve.py

# What a behavior change needs while you work, in about 1.5 min: Boop's
# Swift tests and the firmware's (the engine's and the gel's). Not the
# packages', the tools', the pictures or the mirror: run `check` before
# you push.
quick:
	$(MAKE) build
	cd $(ROOT) && internal/app/tools/run-tests.sh
	cd $(ROOT) && $(PIO) test -e native

# Every check that needs no board or camera, one after another:
# the Swift tests, the firmware's, the tools', the simulator's scenarios
# against the goldens and the Mac's mirror of the board. Some stage Boop's
# pack, which they're written against, so the chosen one is staged again
# at the end.
check: test fw-test tools-test sim mirror
	cd $(ROOT) && python3 characters/charactergen.py --stage

# The board's firmware, as CI builds it, with Boop's pack: apart from
# `check`, as it takes minutes, and then the chosen pack staged again.
boards:
	cd $(ROOT) && $(PIO) run -e amoled206
	cd $(ROOT) && python3 characters/charactergen.py --stage

# Swift unit tests through the XCTest shim (there's no Xcode here):
# `build` (one `swift build` of the whole package, the tests' runner
# included), then the runner, with Boop's pack, which they're written
# against (its name, steering and goldens) whichever pack is chosen;
# every pack's own files are checked by CharacterPackTests. Then the own tests of agent-hooks, mellowharness
# and linkkit, which use Swift Testing and so run under `swift test`, each
# in a build folder of its own. That build now and then fails with "plugin
# for module 'TestingMacros' not found", a toolchain flake, so that
# failure alone is tried again, up to eight tries in all. One test at a
# time: MellowHarness's loop tests wait on the brain's real deadline, which
# a busy CI runner's parallel tests can starve.
SWIFT_PACKAGES := agent-hooks mellowharness linkkit

test:
	$(MAKE) build
	cd $(ROOT) && internal/app/tools/run-tests.sh
	for pkg in $(SWIFT_PACKAGES); do \
	  cd $(ROOT)/$$pkg && mkdir -p .build && for try in 1 2 3 4 5 6 7 8; do \
	    swift test --no-parallel --scratch-path .build/tests > .build/test.log 2>&1; status=$$?; cat .build/test.log; \
	    [ $$status -eq 0 ] && break; \
	    grep -q "plugin for module 'TestingMacros' not found" .build/test.log || exit $$status; \
	    [ $$try -eq 8 ] && exit 1; \
	    echo "$$pkg: the TestingMacros flake; trying again"; \
	  done; \
	done

# internal/tools/.venv with pyserial, Pillow and Textual, for boopctl.
# internal/tools/boopctl makes it through this when it's missing; this also
# refreshes it after internal/tools/requirements.txt changes. A venv that
# already works (a worktree's may be a link to the main checkout's) is
# kept, and only its packages brought up to date. The pinned Pillow and
# Textual need Python 3.10 or later, newer than the Mac's own python3.
tools: tools/.venv/.ok

tools/.venv/.ok: tools/requirements.txt
	@cd $(ROOT) && test -x internal/tools/.venv/bin/python || firmware/tools/find-python.sh >/dev/null \
	  || { echo "tools: boopctl needs Python 3.10 or later, and found none: python3 is $$(python3 --version 2>&1 | cut -d' ' -f2), and no python3.10 to python3.14 (brew install python)" >&2; exit 1; }
	cd $(ROOT) && test -x internal/tools/.venv/bin/python || { $$(firmware/tools/find-python.sh) -m venv internal/tools/.venv \
	  && internal/tools/.venv/bin/pip install --quiet --upgrade pip; }
	cd $(ROOT) && internal/tools/.venv/bin/pip install --quiet -r internal/tools/requirements.txt
	touch $@

# The board's firmware, the AMOLED's.
fw:
	cd $(ROOT) && $(PIO) run -e amoled206

# Firmware unit tests on the Mac: the engine's (internal/firmware/test/,
# on the stub face in internal/firmware/stub_face.h, whatever the pack)
# and the chosen pack's own (its tests/firmware/), which pio.sh stages
# side by side, then LinkKit's device library's own
# (linkkit/device/platformio.ini).
fw-test:
	cd $(ROOT) && $(PIO) test -e native
	cd $(ROOT) && $(PIO) test -d $(ROOT)/linkkit/device -e native

# Every device scenario in the simulator, against the goldens (L1): the
# gel face's, with Boop's pack (characters/boop/tests/golden-gel/, its
# pinned shots only). The PNGs land in
# /tmp/boop-sim/<checkout>/gel/<scenario>/; internal/tools/boopctl sim NAME
# runs one.
sim:
	cd $(ROOT) && internal/tools/boopctl sim

# The simulator (simulator/tests/): its core on the Mac in real time, with
# the test as its front end and at its serial port; then the same core as
# the browser runs it, built to WebAssembly (it needs Emscripten: brew
# install emscripten), and the page's USB cables.
sim-test:
	cd $(ROOT) && $(PIO) run -e native
	cd $(ROOT) && python3 -m unittest discover -s simulator/tests
	cd $(ROOT) && simulator/web/build.sh
	cd $(ROOT) && node --test simulator/tests/*.test.mjs

# The firmware's two WebAssembly builds the Mac app carries, against the
# native simulator: the Mac's mirror of the board (characters/CHARACTER.md
# §9) and the board on the screen, Boop's body for anyone without a board
# (the simulator's core for a page, simulator/README.md). Each is built
# when it's stale (they're a build's output, not checked in), then the
# mirror's page's own tests, then five gel scenarios played on both and on
# the native simulator, each shot the same on all three, pixel for pixel
# (`boopctl mirror --all` for every one). First, that the simulator's
# README says what stands in for every part of the board's hardware
# (simulator/tests/test_parity.py). It needs Emscripten and Node.
mirror:
	cd $(ROOT) && python3 -m unittest discover -s simulator/tests -p test_parity.py
	cd $(ROOT) && firmware/tools/mirror.sh --need
	cd $(ROOT) && app/tools/simulator.sh --need
	cd $(ROOT) && node --test characters/boop/tests/mirror/page.test.mjs
	cd $(ROOT) && internal/tools/boopctl mirror

# Boop's body on the screen, end to end (L0): the app's real window with
# the real page in it, worked as a hand would for half a minute, each
# click checked by what the board says it felt (internal/app/Boop/BodyCheck.swift).
# It shows the window on this Mac's screen, so it needs someone logged in,
# and Emscripten for the page. No Bluetooth and no sound. Apart from
# `check`, as it holds the board to a pace a busy Mac may not keep.
body:
	$(MAKE) app
	cd $(ROOT) && .build/debug/Boop --body-check

# Each pack's demos recorded again where the script has changed since its
# recording, or has none (simulator/tools/demos.py record), several at
# once, each as long as it runs: the recordings the simulator's page plays,
# checked in beside their scripts. Nothing fails on a stale one:
# `simulator/tools/demos.py check` lists them.
# NAMES=… records those again, ALL=1 every one.
demos:
	cd $(ROOT) && simulator/tools/demos.py record $(NAMES) $(if $(ALL),--all)

# Hook → app → USB → device pipeline check (L4), on the board over USB.
e2e:
	$(MAKE) build
	cd $(ROOT) && internal/tools/boopctl e2e

# The tools' own tests, with no board or camera: boopctl's commands (the
# takes they read from the voice pack), the webcam recorder on synthetic video, charactergen's
# staging and studio rules (internal/characters/), the studio's own logic
# and server (with Node), and that the gel slime's generated tables are
# fresh.
tools-test: tools
	cd $(ROOT) && internal/tools/.venv/bin/python -m unittest discover -s internal/tools/boopctl_lib/tests
	cd $(ROOT) && node --test characters/studio/tests/*.test.cjs
	cd $(ROOT) && python3 -m unittest discover -s internal/tools/webcam/tests
	cd $(ROOT) && python3 -m unittest discover -s internal/characters
	cd $(ROOT)/characters/boop && node tools/slimegen/slimegen.mjs --check
