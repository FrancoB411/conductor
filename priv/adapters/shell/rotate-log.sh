#!/bin/sh
# shortcut: [sc-2e9fbbc9] a shell script bounds the server log (capacity rule), replaced by OTP's logger file handler
# for the app log and the system journal for boot output in card 215; the upgrade path is conductor#215
#
# rotate-log.sh <log> <bytes> - the log of a copy of Conductor for Conductor.Adapters.Shell.start/5. It appends each
# line of its input to <log>. When a line does not fit in <bytes>, it moves <log> to <log>.1 (and so deletes the old
# <log>.1), and writes the line to a new <log>. It cuts a line longer than <bytes> to <bytes>, with its newline. So
# <log> and <log>.1 each hold at most <bytes>, and together at most twice <bytes>. When <log> already holds more than
# <bytes> (the build output of a Deploy), it keeps the last <bytes> in <log>.1 first.
# The shell's read takes one line at a time from the pipe, so each line reaches <log> at once. awk does not: mawk, the
# awk of Debian, reads its input in blocks, and holds the lines of a server that keeps running (conductor#110).
# **Bound:** <log> and <log>.1 hold at most twice <bytes> together, after any uptime. Conductor.Runtime.Deploy.Copy
# names the logs of each copy and their <bytes> (guides/architecture/capacity.md, "The Stores of Deploy").
# **Remover:** this script: a move of <log> to <log>.1 deletes the old <log>.1.
# LC_ALL=C: the shell counts bytes, not characters.
export LC_ALL=C
log=$1
bytes=$2
size=$(wc -c < "$log" 2> /dev/null || echo 0)
# Build output over <bytes>: its last <bytes> go to <log>.1, and the server's lines start a new <log>.
if [ "$size" -gt "$bytes" ]; then
  tail -c "$bytes" "$log" > "$log.1"
  : > "$log"
  size=0
fi
exec 4>> "$log"
while IFS= read -r line || [ -n "$line" ]; do
  if [ $((${#line} + 1)) -gt "$bytes" ]; then
    line=$(printf '%.*s' $((bytes - 1)) "$line")
  fi
  length=$((${#line} + 1))
  if [ $((size + length)) -gt "$bytes" ]; then
    mv -f "$log" "$log.1"
    exec 4>> "$log"
    size=0
  fi
  printf '%s\n' "$line" >&4
  size=$((size + length))
done
