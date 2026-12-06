# PlatformIO pre-script for every env: builds the staged character pack's
# firmware sources (.character-build/firmware/src) into the env's own
# $BUILD_DIR/character, so each env keeps its own objects and builds them
# again only when they change.
#
# Every env builds the whole of the pack's firmware.
import os

Import("env")  # noqa: F821

stage = os.path.abspath(os.path.join(env["PROJECT_DIR"], "..", ".character-build"))  # noqa: F821
src = os.path.join(stage, "firmware", "src")

# Outside src/, the pack's sources miss the include paths PlatformIO's
# library finder gives src/, and the faces include LinkKit's
# (render/face.h includes linkkit/clock.h).
env.Append(CPPPATH=[os.path.join(env["PROJECT_DIR"], "..", "linkkit", "device", "src")])  # noqa: F821
env.BuildSources(os.path.join("$BUILD_DIR", "character"), src, ["+<*>"])  # noqa: F821
