#!/bin/sh
# start-copy.sh <log> <bytes> <command> [args...] - the start of a copy of Conductor for
# Conductor.Adapters.Shell.start/5. It starts the command in a session of its own (setsid), so the command outlives the
# copy that started it. It pipes the command's output to rotate-log.sh, in a session of its own too, which appends it
# to <log> and rotates <log> at <bytes>. It prints the process id of the command, which leads its own process group; a
# stop of that group ends the command, and rotate-log.sh then reads the end of its input and exits.
# A background job of a shell with no job control is no process group leader, so setsid needs no fork, and $! is the
# process id of the command itself. Only the brace group gets fd 3, the output of this script, to print the id.
log=$1
bytes=$2
shift 2
rotate=$(dirname "$0")/rotate-log.sh
exec 3>&1
{ setsid "$@" < /dev/null 2>&1 3>&- & echo $! >&3; } |
  setsid "$rotate" "$log" "$bytes" > /dev/null 2>&1 3>&- &
