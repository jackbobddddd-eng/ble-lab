#!/usr/bin/env bash
# The dwell arithmetic: what a chosen speed actually means.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
BIN="$ROOT/.build/release/ble-lab"
fail=0
pass=0

check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ok   $1"
  else fail=$((fail+1)); echo "  FAIL $1: expected [$2] got [$3]"; fi; }

echo "timing"

# how many identities actually went on air in a fixed window
count_events() { # dwell seconds
  "$BIN" --name A --name B --name C --dwell "$1" --seconds "$2" --json 2>/dev/null \
    | grep -c '"event":"advertising"'
}

n=$(count_events 0.2 2)
# 2 s at 0.2 s each, three names looping: expect roughly 10, allow 6..14
if [ "$n" -ge 6 ] && [ "$n" -le 14 ]; then
  pass=$((pass+1)); echo "  ok   0.2s dwell gave $n identities in 2s (expected ~10)"
else
  fail=$((fail+1)); echo "  FAIL 0.2s dwell gave $n identities in 2s, expected 6..14"
fi

n=$(count_events 1.0 3)
# 3 s at 1.0 s each: expect ~3, allow 2..5
if [ "$n" -ge 2 ] && [ "$n" -le 5 ]; then
  pass=$((pass+1)); echo "  ok   1.0s dwell gave $n identities in 3s (expected ~3)"
else
  fail=$((fail+1)); echo "  FAIL 1.0s dwell gave $n identities in 3s, expected 2..5"
fi

# a single name with no-loop is held, not cycled
out=$("$BIN" --name Only --seconds 1 --json 2>/dev/null | grep -c '"event":"advertising"')
check "one name advertises once" "1" "$out"

# rotation actually reaches the last name in the list
out=$("$BIN" --name X1 --name X2 --name X3 --dwell 0.3 --seconds 1.5 --json 2>/dev/null)
case "$out" in
  *'"name":"X3"'*) pass=$((pass+1)); echo "  ok   rotation reaches the last name" ;;
  *) fail=$((fail+1)); echo "  FAIL rotation never reached X3" ;;
esac

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
