#!/usr/bin/env bash
# The interactive session: typing a name puts it on air, and the commands steer
# it. Driven by piping stdin, so it needs no terminal and no Bluetooth scan.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
BIN="$ROOT/.build/release/ble-lab"
fail=0
pass=0

check() { if [ "$2" = "$3" ]; then pass=$((pass+1)); echo "  ok   $1"
  else fail=$((fail+1)); echo "  FAIL $1: expected [$2] got [$3]"; fi; }

contains() { # label needle haystack
  case "$3" in
    *"$2"*) pass=$((pass+1)); echo "  ok   $1" ;;
    *) fail=$((fail+1)); echo "  FAIL $1: output did not contain [$2]" ;;
  esac
}

session() { printf '%s\n' "$@" | "$BIN" 2>&1; }

echo "session"

out=$(session "Test Name" "/quit")
contains "typing a name puts it on air" "on air: Test Name" "$out"

out=$(session "/names" "/quit")
contains "/names with nothing on air says so" "nothing on air yet" "$out"

out=$(session "Alpha" "/names" "/quit")
contains "/names reports the current name" "on air: Alpha" "$out"

out=$(session "Alpha" "Beta" "/quit")
contains "a second name replaces the first" "on air: Beta" "$out"

out=$(session "/loop One,Two,Three" "/quit")
contains "/loop starts the first name" "on air: One" "$out"

out=$(session "/loop" "/quit")
contains "/loop with no names explains itself" "/loop needs names" "$out"

out=$(session "/help" "/quit")
for cmd in "/fast" "/hold" "/loop" "/names" "/list" "/catalog" "/quit"; do
  contains "/help lists $cmd" "$cmd" "$out"
done

out=$(session "/nonsense" "/quit")
contains "unknown command is reported" "unknown command" "$out"

out=$(session "/catalog" "/quit")
contains "/catalog prints a category" "audio:" "$out"

out=$(session "/fast 0.5" "/quit")
contains "/fast accepts an interval" "0.50s" "$out"

out=$(session "/fast" "/quit")
contains "/fast defaults to 0.05" "0.05s" "$out"

# a long name is reported as cut, not silently shortened
out=$(session "123456789012345678901234567890" "/quit")
contains "a 30-byte name is reported as cut" "will be sent cut" "$out"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
