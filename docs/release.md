# Exporting and releases

`export_presets.cfg` has one preset, "Windows Desktop":
- 64-bit x86-64;
- the game packed into the exe (`binary_format/embed_pck`);
- tests, tools, docs and asset sources left out by `exclude_filter`.

Builds go to `build/` (gitignored) and on GitHub releases, never into git.

## Making a build

1. **Export templates:** the 4.7.2 export templates must be installed. The full archive is 1.3 GB, so to
   get only the Windows ones, read the `.tpz` (a zip) over HTTP range requests with Python's `zipfile`.
   Extract `templates/version.txt`, `windows_release_x86_64.exe` and `windows_debug_x86_64.exe` into
   `~/.local/share/godot/export_templates/4.7.2.stable/`.
2. **Export:** run `godot --headless --export-release "Windows Desktop" build/windows/DarkbloodsoulsRing.exe`.
3. **Check it here:** run
   `godot --headless --main-pack build/windows/DarkbloodsoulsRing.exe --quit-after 300`. This loads the
   packed game with the Linux engine, and missing resources show up as errors.
4. **Zip it:** for example `build/release/DarkbloodsoulsRing-Windows-vX.Y.Z.zip`.

## Releasing

- **Versions:** tag `vX.Y.Z`. Bump `application/file_version` and `product_version` in `export_presets.cfg`
  to match.
- **Uploading:** cloud sessions can push code but **can't create GitHub releases** (the API refuses with
  403). Give the zip to the owner to attach under Releases → Draft a new release. A GitHub Actions
  workflow that builds on a pushed tag would remove the manual step; it doesn't exist yet.
- **Unsigned:** the exe isn't code-signed, so Windows SmartScreen warns about an unknown publisher. Say so
  in the release notes (More info → Run anyway).

## Gotchas

- **Icon:** the build uses Godot's default icon (`application/icon` is empty).
- **Renaming:** `config/name` in `project.godot` is the window title and names the `user://` folder.
  Renaming the game resets players' saved settings.
- **Export filter:** anything a scene loads at runtime by path (`load("res://...")` in scripts) must
  not be under an excluded folder.
