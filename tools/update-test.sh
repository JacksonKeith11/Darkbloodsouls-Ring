#!/usr/bin/env bash
# The in-game updater, end to end (see docs/release.md): builds two update packs (v0.0.1 and v0.0.2),
# serves the newer one with a manifest from a local web server, and runs the old one headless:
#   1. it finds v0.0.2, downloads it, checks its SHA-256 and restarts on it
#   2. launched again from the old one, it switches straight to the downloaded v0.0.2
#   3. a pack that was tried and never confirmed is skipped: it stays on the built-in version
#   4. a download with the wrong checksum is refused
# About a minute and a half (two pack exports). Prints PASS/FAIL lines and exits non-zero on a failure.
cd "$(dirname "$0")/.." || exit 1
work=$(mktemp -d)
user_dir="$HOME/.local/share/godot/app_userdata/Darkbloodsouls Ring/update_test"
port=8799
fails=0
check() { if [ "$1" = "0" ]; then echo "PASS  $2"; else echo "FAIL  $2"; fails=$((fails + 1)); fi; }
cleanup() {
  [ -f "$work/project.godot" ] && cp "$work/project.godot" project.godot
  [ -n "${server:-}" ] && kill "$server" 2>/dev/null
  rm -rf "$work" "$user_dir"
}
trap cleanup EXIT

cp project.godot "$work/project.godot"
for v in 0.0.1 0.0.2; do
  cp "$work/project.godot" project.godot
  sed -i "/^config\/version=/d" project.godot
  sed -i "/^config\/name=/a config/version=\"$v\"" project.godot
  godot --headless --export-pack "Windows Desktop" "$work/game-$v.pck" > "$work/export-$v.log" 2>&1
done
cp "$work/project.godot" project.godot
mkdir -p "$work/site"
cp "$work/game-0.0.2.pck" "$work/site/DarkbloodsoulsRing-v0.0.2.pck"
sha=$(sha256sum "$work/site/DarkbloodsoulsRing-v0.0.2.pck" | cut -d' ' -f1)
engine=$(godot --version | head -n1 | grep -oE '^[0-9]+\.[0-9]+(\.[0-9]+)?')
echo "{\"version\": \"0.0.2\", \"pck\": \"DarkbloodsoulsRing-v0.0.2.pck\", \"sha256\": \"$sha\", \"engine\": \"$engine\"}" > "$work/site/update.json"
echo "{\"version\": \"0.0.2\", \"pck\": \"DarkbloodsoulsRing-v0.0.2.pck\", \"sha256\": \"$(printf 'f%.0s' {1..64})\", \"engine\": \"$engine\"}" > "$work/site/bad.json"
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$work/site" > "$work/server.log" 2>&1 &
server=$!
sleep 1

run_old() {  # run the old pack against a manifest; wait for the run (and any restart) to finish
  rm -f "$user_dir/test_result.txt" "$user_dir/test_status.txt"
  DBR_UPDATE_TEST=1 DBR_UPDATE_DIR="user://update_test" DBR_UPDATE_URL="http://127.0.0.1:$port/$1" \
    timeout 90 godot --headless --main-pack "$work/game-0.0.1.pck" > "$work/run.log" 2>&1
  for i in $(seq 1 90); do  # the restarted game is a separate process
    [ -f "$user_dir/test_result.txt" ] || [ -f "$user_dir/test_status.txt" ] && break
    sleep 1
  done
  sleep 1
}

rm -rf "$user_dir"
run_old update.json
[ "$(cat "$user_dir/test_result.txt" 2>/dev/null)" = "0.0.2" ]
check $? "v0.0.1 finds v0.0.2, downloads it, checks it and restarts on it"
run_old update.json
[ "$(cat "$user_dir/test_result.txt" 2>/dev/null)" = "0.0.2" ]
check $? "launched again from v0.0.1, it switches straight to the downloaded v0.0.2"
sed -i '/^ok=/d' "$user_dir/state.cfg"   # as if v0.0.2 had crashed before it confirmed
run_old missing.json
grep -q "didn't start last time" "$work/run.log" && [ ! -f "$user_dir/test_result.txt" ]
check $? "a pack that was tried and never confirmed is skipped: it stays on v0.0.1"
rm -rf "$user_dir"
run_old bad.json
grep -q "^FAILED .*damaged" "$user_dir/test_status.txt" 2>/dev/null && ! ls "$user_dir"/*.pck > /dev/null 2>&1
check $? "a download whose checksum doesn't match is refused and deleted"

if [ "$fails" -eq 0 ]; then echo "RESULT: updater checks passed"; else echo "RESULT: updater checks FAILED"; fi
exit "$fails"
