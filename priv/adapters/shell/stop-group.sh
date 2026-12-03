#!/bin/sh
# stop-group.sh <pid> - the stop of a copy of Conductor for Conductor.Adapters.Shell.stop/1. It sends TERM to the
# process group that <pid> leads, waits at most 5 s for <pid> to end, and then sends KILL to the group.
# The shell's own kill, so no kill program needs to be installed (the CI image has none). No `--`: dash refuses it.
pid=$1
kill -TERM "-$pid" 2> /dev/null || exit 0
for _ in $(seq 50); do
  kill -0 "$pid" 2> /dev/null || exit 0
  grep -q ') Z ' "/proc/$pid/stat" 2> /dev/null && exit 0
  sleep 0.1
done
kill -KILL "-$pid" 2> /dev/null
exit 0
