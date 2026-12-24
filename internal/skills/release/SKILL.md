---
name: release
description: Cut a Boop release that others can run without building — Boop.app in a zip and a board kit (full firmware, a double-click flasher, the voice file for the card) — and publish it as a GitHub release. Use when asked to "release Boop", "cut a release", "make a build to share", or "/release".
---

# Release Boop

`internal/skills/release/release.sh` does the work; this file says how to
drive it. The version is `VERSION`'s, and the tag is `v` plus it.

## Procedure

1. Pick the version. `gh release list` shows the last one. Without one
   from the owner, raise the patch number. Write it to `VERSION`, commit
   that alone ("Boop X.Y.Z"), and push it to `main` once the owner agrees.

2. Build both zips into `.build/release/` (about ten minutes from clean):

   ```sh
   internal/skills/release/release.sh
   ```

3. Check them before publishing: unzip `Boop-X.Y.Z.zip` somewhere new and
   run `codesign --verify --strict --deep` on the app; unzip the board kit
   and see the four images in `firmware/`, `linkkit-flash`, `Flash
   Boop.command` and `card/boop/voice.bin`. With a board free
   (`internal/tools/boopctl board`), run `Flash Boop.command` on it, and
   `internal/tools/boopctl ping` should name the new version.

4. Publish, only when the owner says so: it tags `main` and makes a
   public GitHub release, which can't be taken back quietly.

   ```sh
   internal/skills/release/release.sh --publish
   ```

   It builds again from the clean checkout, so what's published is what
   `main` has. The release's text is `notes.md` here: the steps for
   whoever downloads it. Add what changed with `gh release edit vX.Y.Z --notes-file …` if the owner wants it.

5. Report the release's link.

`SIGN_IDENTITY="Developer ID Application: …"` signs with a Developer ID
once there is one; until then the build is ad hoc, and `notes.md` tells
people to press Open Anyway. `UPDATE_FROM=/path/to/Boop.app` checks that the
new build is signed as the installed one, so macOS keeps its permissions.
