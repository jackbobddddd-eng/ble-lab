#!/usr/bin/env bash
# Argument handling and exit codes. No Bluetooth needed for the failures.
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
"$BIN" >/dev/null 2>&1; check "no arguments exits 2" 2 $?
"$BIN" --name >/dev/null 2>&1; check "--name with no value exits 2" 2 $?
"$BIN" --count 0 >/dev/null 2>&1; check "--count 0 exits 2" 2 $?
"$BIN" --interval 0.1 --name x >/dev/null 2>&1; check "--interval too small exits 2" 2 $?
"$BIN" --nonsense >/dev/null 2>&1; check "unknown option exits 2" 2 $?

msg=$("$BIN" 2>&1 >/dev/null)
case "$msg" in
  *"--name"*) pass=$((pass+1)); echo "  ok   error names the missing flag" ;;
  *) fail=$((fail+1)); echo "  FAIL error does not mention --name: $msg" ;;
esac

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
