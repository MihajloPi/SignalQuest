#!/bin/sh
# Runs the loopback test for every mode, in parallel.  usage: run_all.sh <loopback> [noise]
LOOPBACK=$1 NOISE=${2:-0.02}
export LOOPBACK NOISE
results=$("$LOOPBACK" --list | cut -d' ' -f1 | xargs -P "$(nproc)" -I{} sh -c \
  '"$LOOPBACK" {} $NOISE 2>/dev/null; [ $? -gt 1 ] && echo "FAIL mode {} crashed"; true')
echo "$results" | grep -v '^PASS'
echo "$(echo "$results" | grep -c '^PASS') passed"
! echo "$results" | grep -qv '^PASS'
