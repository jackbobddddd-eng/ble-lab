#!/usr/bin/env bash
# Build once, then run every check.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
cd "$ROOT" || exit 1

echo "building…"
swift build -c release 2>&1 | grep -E "error:" && exit 1

fail=0
for t in "$HERE"/test-*.sh; do
  echo
  echo "=== $(basename "$t") ==="
  bash "$t" || fail=1
done

echo
if [ "$fail" -eq 0 ]; then echo "all suites passed"; else echo "SUITE FAILED"; fi
exit "$fail"
