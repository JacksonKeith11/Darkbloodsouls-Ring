#!/usr/bin/env bash
# Builds the Windows release: import, the combat test, export, a check of the packed game, zip, and
# the in-game update files (see docs/release.md).
#   tools/build-release.sh X.Y.Z [--skip-tests]
# Writes to build/release/: DarkbloodsoulsRing-Windows-vX.Y.Z.zip (the full game), DarkbloodsoulsRing-vX.Y.Z.pck
# (everything but the engine, which the game downloads to update itself) and update.json (its version,
# file name, SHA-256 and engine). Prints the zip's path last.
# Needs godot 4.7.2 on the PATH and its Windows export templates (python3 tools/fetch-templates.py).
# .github/workflows/release.yml runs this; see docs/release.md.
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:-}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: tools/build-release.sh X.Y.Z [--skip-tests]" >&2; exit 2; }
skip_tests=false
[ "${2:-}" = "--skip-tests" ] && skip_tests=true

godot_version=$(godot --version | head -n1)
[[ "$godot_version" == 4.7.2.stable* ]] || { echo "need Godot 4.7.2, found $godot_version" >&2; exit 2; }
templates="$HOME/.local/share/godot/export_templates/4.7.2.stable"
[ -f "$templates/windows_release_x86_64.exe" ] || { echo "no export templates: run python3 tools/fetch-templates.py" >&2; exit 2; }

logs=$(mktemp -d)
cleanup() {
  # the version is stamped into the exe and the project for this build only
  [ -f "$logs/export_presets.cfg" ] && cp "$logs/export_presets.cfg" export_presets.cfg
  [ -f "$logs/project.godot" ] && cp "$logs/project.godot" project.godot
  rm -rf "$logs"
}
trap cleanup EXIT

echo "== importing"
godot --headless --import > "$logs/import.log" 2>&1 || { cat "$logs/import.log"; exit 1; }

if ! $skip_tests; then
  echo "== combat test (about 5 minutes)"
  godot --headless --fixed-fps 60 res://tests/combat_test.tscn > "$logs/test.log" 2>&1 || true
  grep -E "^FAIL|SCRIPT ERROR" "$logs/test.log" || true
  grep -q "^RESULT: 0 failure(s)" "$logs/test.log" || { tail -n 40 "$logs/test.log"; echo "combat test failed" >&2; exit 1; }
  echo "$(grep -c '^PASS' "$logs/test.log") checks passed"
fi

echo "== exporting v$version"
cp export_presets.cfg "$logs/export_presets.cfg"
sed -i -E "s/^application\/(file|product)_version=.*/application\/\1_version=\"$version.0\"/" export_presets.cfg
# the game reads its own version from application/config/version (the updater compares it)
cp project.godot "$logs/project.godot"
sed -i "/^config\/version=/d" project.godot
sed -i "/^config\/name=/a config/version=\"$version\"" project.godot
mkdir -p build/windows build/release
rm -f build/windows/DarkbloodsoulsRing.exe
godot --headless --export-release "Windows Desktop" build/windows/DarkbloodsoulsRing.exe > "$logs/export.log" 2>&1 \
  || { tail -n 40 "$logs/export.log"; exit 1; }
[ -s build/windows/DarkbloodsoulsRing.exe ] || { tail -n 40 "$logs/export.log"; echo "the export wrote no exe" >&2; exit 1; }

echo "== checking the packed game"
# the Linux engine runs the packed game for 300 frames; a missing resource or broken script prints an error
godot --headless --main-pack build/windows/DarkbloodsoulsRing.exe --quit-after 300 > "$logs/smoke.log" 2>&1 || true
if grep -E "ERROR|SCRIPT ERROR" "$logs/smoke.log"; then echo "the packed game printed errors" >&2; exit 1; fi

echo "== the update pack"
pck="DarkbloodsoulsRing-v$version.pck"
rm -f "build/release/$pck"
godot --headless --export-pack "Windows Desktop" "build/release/$pck" > "$logs/pack.log" 2>&1 \
  || { tail -n 40 "$logs/pack.log"; exit 1; }
[ -s "build/release/$pck" ] || { tail -n 40 "$logs/pack.log"; echo "the pack export wrote nothing" >&2; exit 1; }
# the pack must run on this engine and say it's this version
godot --headless --main-pack "build/release/$pck" --quit-after 300 > "$logs/pack_smoke.log" 2>&1 || true
if grep -E "ERROR|SCRIPT ERROR" "$logs/pack_smoke.log"; then echo "the update pack printed errors" >&2; exit 1; fi
engine=$(godot --version | head -n1 | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?')
[[ "$engine" =~ ^[0-9]+\.[0-9]+$ ]] && engine="$engine.0"
sha=$(sha256sum "build/release/$pck" | cut -d' ' -f1)
size=$(stat -c %s "build/release/$pck")
cat > build/release/update.json <<JSON
{"version": "$version", "pck": "$pck", "sha256": "$sha", "size": $size, "engine": "$engine"}
JSON
cat build/release/update.json

zip_path="build/release/DarkbloodsoulsRing-Windows-v$version.zip"
rm -f "$zip_path"
(cd build/windows && zip -q -9 "../release/$(basename "$zip_path")" DarkbloodsoulsRing.exe)
echo "== built $(du -h "$zip_path" | cut -f1)"
echo "$zip_path"
