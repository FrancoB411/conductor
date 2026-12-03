#!/bin/sh
# start-copy.sh <log> <command> [args...] - the start of a copy of Conductor for Conductor.Adapters.Shell.start/4.
# It starts the command in a session of its own (setsid), so the command outlives the copy that started it, and
# appends the command's output to <log>. It prints the process id of the command, which leads its own process group.
# A background job of a shell with no job control is no process group leader, so setsid needs no fork, and $! is the
# process id of the command itself.
log=$1
shift
setsid "$@" >> "$log" 2>&1 < /dev/null &
echo $!
