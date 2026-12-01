#!/usr/bin/env bash
# Online co-op checks: a host and a client on this machine, against each other over localhost.
#   tools/net-test.sh [--relay] [golem|hunter|executioner|clockwork]   (about a minute per boss; all four if none is given),
# then a round with three knights.
# --relay goes through a relay instead of a direct connection: DBR_RELAY_URL must name a running one
# (the website's app/gamerelay, e.g. `uvicorn app.main:app --port 8765` in that repo, then
# DBR_RELAY_URL=ws://127.0.0.1:8765/netrelay/ws).
# Prints both processes' PASS/FAIL lines and exits non-zero if either failed.
cd "$(dirname "$0")/.." || exit 1
mode=""
if [ "${1:-}" = "--relay" ]; then
  mode="relay"; shift
  [ -n "${DBR_RELAY_URL:-}" ] || { echo "--relay needs DBR_RELAY_URL"; exit 2; }
fi
bosses=("${1:-golem}")
[ -z "${1:-}" ] && bosses=(golem hunter executioner clockwork)
logs=$(mktemp -d)
export DBR_CODE_FILE="$logs/code"
status=0
for boss in "${bosses[@]}"; do
  rm -f "$DBR_CODE_FILE"
  godot --headless res://tests/net_test.tscn -- host "$boss" $mode > "$logs/host.log" 2>&1 &
  host=$!
  godot --headless res://tests/net_test.tscn -- client "$boss" $mode > "$logs/client.log" 2>&1 &
  client=$!
  wait "$host"; h=$?
  wait "$client"; c=$?
  echo "== $boss ${mode:-direct}"
  grep -h -E "^(PASS|FAIL)|SCRIPT ERROR" "$logs/host.log" "$logs/client.log"
  [ "$h" -ne 0 ] || [ "$c" -ne 0 ] && status=1
done
# three knights: what one client does reaches the other through the host
rm -f "$DBR_CODE_FILE"
godot --headless res://tests/net_three.tscn -- host $mode > "$logs/h3.log" 2>&1 &
p0=$!
godot --headless res://tests/net_three.tscn -- client $mode > "$logs/c3a.log" 2>&1 &
p1=$!
godot --headless res://tests/net_three.tscn -- client $mode > "$logs/c3b.log" 2>&1 &
p2=$!
r=0
for p in $p0 $p1 $p2; do wait "$p" || r=1; done
echo "== three knights ${mode:-direct}"
grep -h -E "^(PASS|FAIL)|SCRIPT ERROR" "$logs/h3.log" "$logs/c3a.log" "$logs/c3b.log"
[ "$r" -ne 0 ] && status=1
rm -rf "$logs"
if [ "$status" -eq 0 ]; then echo "RESULT: online checks passed"; else echo "RESULT: online checks FAILED"; fi
exit "$status"
