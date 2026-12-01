#!/usr/bin/env bash
# Every check before a push: the combat test (about 25 s), then the online checks (about 20 s).
#   tools/check.sh [--relay]      (--relay also needs DBR_RELAY_URL; see tools/net-test.sh)
# Prints any failures and both results, and exits non-zero if either failed.
cd "$(dirname "$0")/.." || exit 1
logs=$(mktemp -d)
godot --headless --fixed-fps 60 res://tests/combat_test.tscn > "$logs/combat.log" 2>&1
c=$?
grep -E "^FAIL|SCRIPT ERROR" "$logs/combat.log"
echo "combat: $(grep -c '^PASS' "$logs/combat.log") passed, $(grep -E '^RESULT' "$logs/combat.log" || echo 'no RESULT line (did it crash?)')"
tools/net-test.sh "$@" > "$logs/net.log" 2>&1
n=$?
grep -E "^FAIL|SCRIPT ERROR" "$logs/net.log"
echo "online: $(grep -c '^PASS' "$logs/net.log") passed, $(tail -n 1 "$logs/net.log")"
rm -rf "$logs"
[ "$c" -eq 0 ] && [ "$n" -eq 0 ]
