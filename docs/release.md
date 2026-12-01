# Exporting and releases

`export_presets.cfg` has one preset, "Windows Desktop":
- 64-bit x86-64;
- the game packed into the exe (`binary_format/embed_pck`);
- tests, tools, docs and asset sources left out by `exclude_filter`.

Builds go to `build/` (gitignored) and on GitHub releases, never into git.

## Releasing (GitHub Actions)

`.github/workflows/release.yml` builds and publishes a release:
- **Run it:** on GitHub, Actions → Release → Run workflow, from `main`. Give a version (`0.2.0`), optionally
  what's new, and whether to skip the test or make a draft. Pushing a tag `vX.Y.Z` runs it too (always with
  the test), but cloud sessions can't push tags, so from here ask the owner to run it.
- **What it does:** installs Godot 4.7.2 and the Windows templates (cached between runs), then runs
  `tools/build-release.sh`, keeps the zip with the run (Actions artifact), and creates the release: the tag
  on that commit, the zip, the notes (what's new, then `.github/release-notes.md`, then GitHub's generated
  changelog link). It refuses a version that's already released.
- **The version** is stamped for that build only: into the exe (`file_version`, `product_version` in
  `export_presets.cfg`) and into the game (`application/config/version` in `project.godot`, which the updater
  reads); the committed files keep their values, so there's nothing to bump by hand.
- **The assets:** the zip (the whole game, for new players), `DarkbloodsoulsRing-vX.Y.Z.pck` (everything but
  the engine) and `update.json` (`version`, `pck`, `sha256`, `size`, `engine`), for the in-game updater.
- **About 10 minutes**, most of it the combat test.

## In-game updates

`scripts/updater.gd` (autoload `Updater`) lets an installed game update itself without a new zip:
- **Checking:** on launch it fetches `https://github.com/JacksonKeith11/darkbloodsouls-ring/releases/latest/download/update.json`
  (GitHub redirects `latest/download/<asset>` to the newest release's file, so no API or token is needed). The
  title screen shows the version and what it found: up to date, "Update to vX" (newer, same engine), or
  "Get vX" (a new engine: the exe must be replaced, so it opens the release page).
- **Updating:** "Update" downloads the pack into `user://update`, checks its SHA-256 against the manifest,
  records it in `user://update/state.cfg`, and restarts: `OS.create_process(<exe>, ["--main-pack", <pack>, "--",
  "--updated"])`, then quits. The pack is the whole game, so new scripts, classes and assets all come with it.
- **Every launch after:** the exe starts, the updater sees a newer pack in its state (`pack_to_start()`) and
  restarts on it at once. A newer exe (a fresh zip) ignores older packs. Old packs are deleted once a newer
  one has started (Windows locks the one in use, so each version has its own file name).
- **If a pack is broken:** before first starting on a pack the state records `tried`; the game confirms with
  `ok` once `main.gd` has loaded (`confirm_started()`). A pack that was tried and never confirmed is skipped
  from then on, so the game falls back to the version inside the exe.
- **Off** in development builds (no version stamped), in the editor and headless, and when the player turns
  off Settings → "Check for updates".
- **Online:** the host refuses a client on another version ("update so you match"), since different
  releases disagree about moves and messages. Development builds (no version) don't check.
- **Testing it:** `tools/update-test.sh` builds v0.0.1 and v0.0.2 packs, serves v0.0.2 from a local web server
  and runs v0.0.1 headless (`DBR_UPDATE_TEST`, `DBR_UPDATE_URL`, `DBR_UPDATE_DIR`): it downloads, checks and
  restarts on v0.0.2; a second launch switches straight to it; a pack that never confirmed is skipped; a bad
  checksum is refused. About 20 seconds. Run it after changing `updater.gd`, `build-release.sh` or the restart.
- **The first release with packs** is the first an installed game can update from: players on v0.2.0 (which
  had no updater) download the next zip once, and update in-game from then on.

## Making a build by hand

`tools/build-release.sh X.Y.Z [--skip-tests]` does steps 2–4 below (import, the combat test, export, the
packed-game check that fails on any error line, the zip) and prints the zip's path. Step 1 is
`python3 tools/fetch-templates.py`.

1. **Export templates:** the 4.7.2 export templates must be installed. The full archive is 1.3 GB, so
   `tools/fetch-templates.py` reads only the Windows ones out of the `.tpz` (a zip) over HTTP range
   requests, into `~/.local/share/godot/export_templates/4.7.2.stable/`.
2. **Export:** run `godot --headless --export-release "Windows Desktop" build/windows/DarkbloodsoulsRing.exe`.
3. **Check it here:** run
   `godot --headless --main-pack build/windows/DarkbloodsoulsRing.exe --quit-after 300`. This loads the
   packed game with the Linux engine, and missing resources show up as errors.
4. **Zip it:** for example `build/release/DarkbloodsoulsRing-Windows-vX.Y.Z.zip`.

## Notes

- **Cloud sessions can't release:** they can push code, but creating a release ("not permitted for this
  session type") and pushing tags (403) are refused. Use the workflow, run by the owner.
- **Unsigned:** the exe isn't code-signed, so Windows SmartScreen warns about an unknown publisher. Say so
  in the release notes (More info → Run anyway).

## Gotchas

- **The editor binary runs packs as "editor":** `OS.has_feature("editor")` is true when the editor build runs
  a pack with `--main-pack` (as the update test and the build smoke checks do), so the updater only skips the
  editor outside test mode. Exported games never report it.
- **The smoke checks fail on any error line,** including "resources still in use at exit": something still
  playing or held when the engine quits (the title music did, until `music.gd` stopped playing headless).
- **A pack needs the same engine:** a pack exported with 4.7.2 only runs on the 4.7.2 exe. After an engine
  upgrade, `update.json`'s `engine` differs and the game asks for the new zip instead.

- **Icon:** the build uses Godot's default icon (`application/icon` is empty).
- **Renaming:** `config/name` in `project.godot` is the window title and names the `user://` folder.
  Renaming the game resets players' saved settings.
- **Export filter:** anything a scene loads at runtime by path (`load("res://...")` in scripts) must
  not be under an excluded folder.
