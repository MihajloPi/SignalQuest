#!/bin/sh
# Copyright (C) 2026 MihajloPi and SignalQuest contributors
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs switch_send from SSTV to every mode that sends text, and from modes that
# cannot send text to BPSK-31, and checks which modes send an RSID.
#  usage: switch_send.sh <switch_send> <loopback>
SWITCH_SEND=$1 LOOPBACK=$2
export SWITCH_SEND
id() { "$LOOPBACK" --list | awk -v name="$1" '$2 == name { print $1; exit }'; }
psk=$(id BPSK-31)
sstv=$(id Robot)
results=$({
  for first in "$sstv" "$(id SSB)" "$(id WWV)" "$(id CW)"; do
    echo "$first $psk"
  done
  for mode in CW BPSK-31 RTTY-45 MFSK-32; do
    echo "$psk $(id "$mode") rsid"
  done
  "$LOOPBACK" --list |
    grep -vE ' (NULL|SSB|WWV|Freq.*|WEFAX.*)$' |
    awk -v sstv="$sstv" '{ m = $1 % 1000; if (m != sstv % 1000 && $2 != "KG-STV" && !/APT/) print sstv, $1 }'
} | xargs -P "$(nproc)" -L1 "$SWITCH_SEND" 2>/dev/null)
echo "$results" | grep -v '^PASS'
echo "$(echo "$results" | grep -c '^PASS') passed"
! echo "$results" | grep -qv '^PASS'
