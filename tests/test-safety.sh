#!/usr/bin/env bash
# The assertions that stop this repo becoming something else later.
#
# ble-lab advertises. It must never connect, pair, write, read a characteristic
# or talk to another device. These checks fail the build if a later edit adds
# any of it, which is the only reliable way to keep that promise.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
SRC="$ROOT/Sources/ble-lab"
fail=0
pass=0

forbid() { # description pattern
  if grep -rqE "$2" "$SRC"; then
    echo "  FAIL $1 (found: $2)"; fail=$((fail+1))
  else
    echo "  ok   $1"; pass=$((pass+1))
  fi
}

require() { # description pattern
  if grep -rqE "$2" "$SRC"; then
    echo "  ok   $1"; pass=$((pass+1))
  else
    echo "  FAIL $1 (missing: $2)"; fail=$((fail+1))
  fi
}

echo "safety: nothing that touches another device"
forbid "no connect to a peripheral"      "\.connect\("
forbid "no cancelPeripheralConnection"   "cancelPeripheralConnection"
forbid "no pairing"                      "pair\(|pairing"
forbid "no characteristic read/write"    "readValue\(|writeValue\(|setNotifyValue"
forbid "no service discovery"            "discoverServices|discoverCharacteristics"
forbid "no shelling out"                 "Process\(\)|/bin/(ba)?sh"
forbid "no network access"               "URLSession|NWConnection|socket\("

echo
echo "safety: it does advertise, and does tag"
require "it starts an advertisement"     "startAdvertising"
require "it carries a tag UUID"          "8EC90001-F315-4F60-9FB8-838830DAEA50"
require "it reports packet size"         "packet_bytes"

echo
echo "safety: no privilege escalation"
forbid "no sudo in sources"              "sudo"
forbid "no setuid"                       "setuid"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
