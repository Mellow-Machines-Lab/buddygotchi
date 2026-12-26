---
name: release
description: Cut a Boop release that others can run without building — Boop.app in a zip and a board kit (full firmware, a double-click flasher, the voice file for the card) — and publish it as a GitHub release. Use when asked to "release Boop", "cut a release", "make a build to share", or "/release".
---

# Release Boop

`internal/skills/release/release.sh` does the work; this file says how to
drive it, and is the one release guide. Only the owner tags and pushes, or
says to.

The version is `VERSION`'s, and the tag is `v` plus it. `VERSION` is the only
place it's written: the app compiles it in (`BoopVersion`), the firmware's
build reads it, and `make bundle` stamps it into `Boop.app`'s Info.plist, with
the commit count as the build number. App and firmware share it: an app offers
its own firmware to a board that runs an older version, or the same one built
with another character pack (Settings, Device).

## Procedure

1. Pick the version. `gh release list` shows the last one. Without one
   from the owner, raise the patch number. Write it to `VERSION`, commit
   that alone ("Boop X.Y.Z"), and push it to `main` once the owner agrees.

2. Run the checks: `make -C internal check`, then `make -C internal body`
   (Boop's body on the screen, worked as a hand would).

3. Build both zips into `.build/release/` (about ten minutes from clean):

   ```sh
   internal/skills/release/release.sh
   ```

4. Check them before publishing: unzip `Boop-X.Y.Z.zip` somewhere new and
   run `codesign --verify --strict --deep` on the app; unzip the board kit
   and see the four images in `firmware/`, `linkkit-flash`, `Flash
   Boop.command` and `card/boop/voice.bin`. With a board free
   (`internal/tools/boopctl board`), run `Flash Boop.command` on it, and
   `internal/tools/boopctl ping` should name the new version.

5. Ask the owner to try the app by hand: put `Boop.app` in `/Applications`
   and open it from there, set it up, allow Bluetooth, the mic and speech,
   connect a board, see a hook arrive (`internal/skills/doctor/doctor.sh`),
   open an agent's session from the popover, update a board from Settings,
   and uninstall from Settings. Then once more on a folder of its own with no
   board: choose "On your screen" in setup, and see no Bluetooth prompt.

6. Publish, only when the owner says so: it tags `main` and makes a
   public GitHub release, which can't be taken back quietly.

   ```sh
   internal/skills/release/release.sh --publish
   ```

   It builds again from the clean checkout, so what's published is what
   `main` has. The release's text is `notes.md` here: the steps for
   whoever downloads it. Add what changed with `gh release edit vX.Y.Z --notes-file …` if the owner wants it.

7. Report the release's link.

`SIGN_IDENTITY="Developer ID Application: …"` signs with a Developer ID
once there is one; until then the build is ad hoc, and `notes.md` tells
people to press Open Anyway. `UPDATE_FROM=/path/to/Boop.app` checks that the
new build is signed as the installed one, so macOS keeps its permissions.

## Not yet

- **A Developer ID, notarizing and stapling** (`notarytool`), so Gatekeeper
  opens the app on another Mac without Open Anyway.
- **Updates in the app** (Sparkle) and an appcast to publish them on.
- **Release builds in CI**, with the certificate and keys as secrets, and its
  checkout's whole history for the build number.
