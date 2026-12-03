#!/bin/sh
# stop-group.sh <pid> - the stop of a copy of Conductor for Conductor.Adapters.Shell.stop/1. It sends TERM to the
# process group that <pid> leads, and waits at most 5 s for <pid> to end. Then it sends KILL to the group, and waits
# at most 1 s more: the kernel ends a killed process a moment after the signal, so the stop returns when it is gone.
# The shell's own kill, so no kill program needs to be installed (the CI image has none). No `--`: dash refuses it.
pid=$1
# A process that does not answer signal 0, or a zombie (an ended process whose parent has not read its exit), is gone.
gone() { ! kill -0 "$pid" 2> /dev/null || grep -q ') Z ' "/proc/$pid/stat" 2> /dev/null; }
# wait_gone <tenths of a second>
wait_gone() {
  for _ in $(seq "$1"); do
    gone && return 0
    sleep 0.1
  done
  gone
}
kill -TERM "-$pid" 2> /dev/null || exit 0
wait_gone 50 && exit 0
kill -KILL "-$pid" 2> /dev/null
wait_gone 10
exit 0
