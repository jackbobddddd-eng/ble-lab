#!/usr/bin/env bash
# Packet sizing: the arithmetic that decides what a scanner sees.
# Pure functions behind a flag, so this needs no Bluetooth at all.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
BIN="$ROOT/.build/release/ble-lab"
fail=0
pass=0

check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ok   $1"
  else fail=$((fail+1)); echo "  FAIL $1: expected [$2] got [$3]"; fi; }

field() { echo "$1" | grep -o "\"$2\":[^,}]*" | cut -d: -f2 | tr -d '"'; }

advertise() { # name -> first json line
  "$BIN" --name "$1" --dwell 0.2 --seconds 0.6 --json 2>/dev/null | head -1
}

echo "packet sizing"

# 8-byte name + tag: 3 flags + 2 + 8 name + 18 uuid = 31, exactly the limit
out=$(advertise "Lab-1234")
check "8-byte name keeps the tag" "true"  "$(field "$out" tag)"
check "8-byte name fits"          "true"  "$(field "$out" fits)"
check "8-byte packet is 31 bytes" "31"    "$(field "$out" packet_bytes)"

# 9 bytes cannot fit beside the tag; the tag is dropped, the name stays whole
out=$(advertise "Lab-12345")
check "9-byte name drops the tag"   "false" "$(field "$out" tag)"
check "9-byte name fits whole"      "true"  "$(field "$out" fits)"
check "9-byte name is not cut"      "Lab-12345" "$(field "$out" name)"

# 26 bytes is the longest name a legacy packet carries alone
out=$(advertise "12345678901234567890123456")
check "26-byte name fits whole" "true" "$(field "$out" fits)"

# 27 bytes does not, and the report says it was cut rather than pretending
out=$(advertise "123456789012345678901234567")
check "27-byte name reported as not fitting" "false" "$(field "$out" fits)"
check "27-byte name sent as 26" "12345678901234567890123456" "$(field "$out" name)"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
