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
- **The version** is stamped into the exe for that build only (`file_version`, `product_version` in
  `export_presets.cfg`); the committed file keeps its value, so there's nothing to bump by hand.
- **About 10 minutes**, most of it the combat test.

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

- **Icon:** the build uses Godot's default icon (`application/icon` is empty).
- **Renaming:** `config/name` in `project.godot` is the window title and names the `user://` folder.
  Renaming the game resets players' saved settings.
- **Export filter:** anything a scene loads at runtime by path (`load("res://...")` in scripts) must
  not be under an excluded folder.
