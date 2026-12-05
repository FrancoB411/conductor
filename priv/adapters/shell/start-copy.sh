#!/bin/sh
# start-copy.sh <log> <command> [args...] - the start of a copy of Conductor for Conductor.Adapters.Shell.start/4. It
# starts the command in a session of its own (setsid), so the command outlives the copy that started it, and appends
# the command's output to <log>. It prints the process id of the command, which leads its own process group.
# A background job of a shell with no job control is no process group leader, so setsid needs no fork, and $! is the
# process id of the command itself.
# **Bound:** the command is the server of a release: its Logger writes to the server log of the copy, which rotates
# (config/runtime.exs). So <log> gets only the lines the server writes before Logger starts and as it ends, a few KB for
# each start (guides/architecture/capacity.md, "The Stores of Deploy").
# **Remover:** each Deploy writes <log> new (Conductor.Runtime.Deploy.Standby).
log=$1
shift
setsid "$@" < /dev/null >> "$log" 2>&1 &
echo $!
