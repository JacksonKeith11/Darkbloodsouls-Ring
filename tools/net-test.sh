#!/usr/bin/env bash
# Online co-op checks: a host and a client on this machine, against each other over localhost.
#   tools/net-test.sh [golem|hunter]     (about a minute; both if no boss is given)
# Prints both processes' PASS/FAIL lines and exits non-zero if either failed.
cd "$(dirname "$0")/.." || exit 1
bosses=("${1:-golem}")
[ -z "$1" ] && bosses=(golem hunter)
logs=$(mktemp -d)
status=0
for boss in "${bosses[@]}"; do
  godot --headless res://tests/net_test.tscn -- host "$boss" > "$logs/host.log" 2>&1 &
  host=$!
  godot --headless res://tests/net_test.tscn -- client "$boss" > "$logs/client.log" 2>&1 &
  client=$!
  wait "$host"; h=$?
  wait "$client"; c=$?
  echo "== $boss"
  grep -h -E "^(PASS|FAIL)|SCRIPT ERROR" "$logs/host.log" "$logs/client.log"
  [ "$h" -ne 0 ] || [ "$c" -ne 0 ] && status=1
done
rm -rf "$logs"
if [ "$status" -eq 0 ]; then echo "RESULT: online checks passed"; else echo "RESULT: online checks FAILED"; fi
exit "$status"
