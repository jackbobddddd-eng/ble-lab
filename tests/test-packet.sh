#!/usr/bin/env bash
# Packet sizing: the arithmetic that decides what a scanner sees.
# Pure functions, so this needs no Bluetooth at all and runs in CI.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
BIN="$ROOT/.build/release/ble-lab"
fail=0
pass=0

check() { # name expected actual
  if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ok   $1"
  else fail=$((fail+1)); echo "  FAIL $1: expected [$2] got [$3]"; fi
}

echo "packet sizing"

# 8-byte name + tag: 3 flags + 2 + 8 name + 18 uuid = 31, exactly the limit
out=$("$BIN" --name "Lab-1234" --seconds 0.4 --json 2>/dev/null | head -1)
check "8-byte name is tagged" '"tag":true' "$(echo "$out" | grep -o '"tag":[a-z]*')"
check "8-byte name fits" '"name_fits":true' "$(echo "$out" | grep -o '"name_fits":[a-z]*')"
check "8-byte packet is 31 bytes" '31' "$(echo "$out" | grep -o '"packet_bytes":[0-9]*' | cut -d: -f2)"

# 9 bytes cannot fit beside the tag; the tag is dropped, the name stays whole
out=$("$BIN" --name "Lab-12345" --seconds 0.4 --json 2>/dev/null | head -1)
check "9-byte name drops the tag" '"tag":false' "$(echo "$out" | grep -o '"tag":[a-z]*')"
check "9-byte name still fits whole" '"name_fits":true' "$(echo "$out" | grep -o '"name_fits":[a-z]*')"
check "9-byte name is not cut" '"name":"Lab-12345"' "$(echo "$out" | grep -o '"name":"Lab-12345"')"

# 26 bytes is the longest name a legacy packet can carry alone
out=$("$BIN" --name "12345678901234567890123456" --seconds 0.4 --json 2>/dev/null | head -1)
check "26-byte name fits whole" '"name_fits":true' "$(echo "$out" | grep -o '"name_fits":[a-z]*')"

# 27 bytes does not, and the report says it was cut rather than pretending
out=$("$BIN" --name "123456789012345678901234567" --seconds 0.4 --json 2>/dev/null | head -1)
check "27-byte name is cut" '"truncated":true' "$(echo "$out" | grep -o '"truncated":[a-z]*')"
check "27-byte name reported as not fitting" '"name_fits":false' "$(echo "$out" | grep -o '"name_fits":[a-z]*')"
check "27-byte name sent as 26" '"name":"12345678901234567890123456"' "$(echo "$out" | grep -o '"name":"[^"]*"' | head -1)"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
