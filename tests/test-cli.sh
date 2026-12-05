#!/usr/bin/env bash
# Argument handling, exit codes and the built-in catalog.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
BIN="$ROOT/.build/release/ble-lab"
fail=0
pass=0

check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ok   $1"
  else fail=$((fail+1)); echo "  FAIL $1: expected [$2] got [$3]"; fi; }

echo "cli"

"$BIN" --help >/dev/null 2>&1; check "--help exits 0" 0 $?
"$BIN" --catalog >/dev/null 2>&1; check "--catalog exits 0" 0 $?
"$BIN" --name >/dev/null 2>&1; check "--name with no value exits 2" 2 $?
"$BIN" --count 0 >/dev/null 2>&1; check "--count 0 exits 2" 2 $?
"$BIN" --dwell 0.001 >/dev/null 2>&1; check "--dwell too small exits 2" 2 $?
"$BIN" --pick nonsense >/dev/null 2>&1; check "--pick with a bad category exits 2" 2 $?
"$BIN" --nonsense >/dev/null 2>&1; check "unknown option exits 2" 2 $?

echo
echo "catalog"

catalog=$("$BIN" --catalog 2>&1)
for category in audio phone computer wearable peripheral home tv car beacon fun; do
  case "$catalog" in
    *"$category"*) pass=$((pass+1)); echo "  ok   catalog has $category" ;;
    *) fail=$((fail+1)); echo "  FAIL catalog missing $category" ;;
  esac
done
case "$catalog" in
  *"iPhone"*) pass=$((pass+1)); echo "  ok   catalog has iPhone" ;;
  *) fail=$((fail+1)); echo "  FAIL catalog missing iPhone" ;;
esac

# every preset must fit a legacy packet, or the catalog is lying
for name in "AirPods Pro" "Sony WH-1000XM5" "Not A Real Device"; do
  out=$("$BIN" --name "$name" --dwell 0.2 --seconds 0.5 --json 2>/dev/null | head -1)
  fits=$(echo "$out" | grep -o '"fits":[a-z]*' | cut -d: -f2)
  check "catalog name \"$name\" fits" "true" "$fits"
done

echo
echo "hold last identity"

hold_log="$ROOT/.build/hold-last.jsonl"
"$BIN" --count 3 --dwell 0.02 --json >"$hold_log" 2>&1 &
hold_pid=$!
holding_seen=0
for _ in {1..50}; do
  if grep -q '"event":"holding".*"name":"LabNode-3"' "$hold_log"; then
    holding_seen=1
    break
  fi
  kill -0 "$hold_pid" 2>/dev/null || break
  sleep 0.1
done
check "count run reports holding LabNode-3" 1 "$holding_seen"

# Several dwell periods after the last name, the process must still be alive.
sleep 0.2
if kill -0 "$hold_pid" 2>/dev/null; then still_running=1; else still_running=0; fi
check "last identity stays on air after its dwell" 1 "$still_running"
kill -INT "$hold_pid" 2>/dev/null || true
wait "$hold_pid" 2>/dev/null || true

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
