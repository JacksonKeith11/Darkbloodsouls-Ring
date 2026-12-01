#!/usr/bin/env bash
# Online co-op checks: a host and a client on this machine, against each other over localhost.
#   tools/net-test.sh [--relay] [golem|hunter|executioner|clockwork]   (all four if none is given),
# then a round with three knights. The rounds run side by side, each on its own port (and with its
# own room-code file), so the whole set takes about as long as the slowest round: under half a minute.
# --relay goes through a relay instead of a direct connection: DBR_RELAY_URL must name a running one
# (the website's app/gamerelay, e.g. `uvicorn app.main:app --port 8765` in that repo, then
# DBR_RELAY_URL=ws://127.0.0.1:8765/netrelay/ws).
# Prints every process's PASS/FAIL lines, round by round, and exits non-zero if any failed.
cd "$(dirname "$0")/.." || exit 1
mode=""
if [ "${1:-}" = "--relay" ]; then
  mode="relay"; shift
  [ -n "${DBR_RELAY_URL:-}" ] || { echo "--relay needs DBR_RELAY_URL"; exit 2; }
fi
bosses=("${1:-golem}")
[ -z "${1:-}" ] && bosses=(golem hunter executioner clockwork)
logs=$(mktemp -d)
pids=()
port=24720
# one host and one client per boss
for boss in "${bosses[@]}"; do
  (
    export DBR_PORT=$port DBR_CODE_FILE="$logs/$boss.code"
    godot --headless res://tests/net_test.tscn -- host "$boss" $mode > "$logs/$boss.host.log" 2>&1 &
    h=$!
    godot --headless res://tests/net_test.tscn -- client "$boss" $mode > "$logs/$boss.client.log" 2>&1 &
    c=$!
    s=0
    wait "$h" || s=1
    wait "$c" || s=1
    exit $s
  ) &
  pids+=($!)
  port=$((port + 1))
done
# three knights: what one client does reaches the other through the host
(
  export DBR_PORT=$port DBR_CODE_FILE="$logs/three.code"
  godot --headless res://tests/net_three.tscn -- host $mode > "$logs/three.h.log" 2>&1 &
  p0=$!
  godot --headless res://tests/net_three.tscn -- client $mode > "$logs/three.a.log" 2>&1 &
  p1=$!
  godot --headless res://tests/net_three.tscn -- client $mode > "$logs/three.b.log" 2>&1 &
  p2=$!
  s=0
  for p in $p0 $p1 $p2; do wait "$p" || s=1; done
  exit $s
) &
pids+=($!)
status=0
for p in "${pids[@]}"; do wait "$p" || status=1; done
for boss in "${bosses[@]}"; do
  echo "== $boss ${mode:-direct}"
  grep -h -E "^(PASS|FAIL)|SCRIPT ERROR" "$logs/$boss.host.log" "$logs/$boss.client.log"
done
echo "== three knights ${mode:-direct}"
grep -h -E "^(PASS|FAIL)|SCRIPT ERROR" "$logs/three.h.log" "$logs/three.a.log" "$logs/three.b.log"
rm -rf "$logs"
if [ "$status" -eq 0 ]; then echo "RESULT: online checks passed"; else echo "RESULT: online checks FAILED"; fi
exit "$status"
