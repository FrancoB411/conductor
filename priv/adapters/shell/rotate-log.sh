#!/bin/sh
# rotate-log.sh <log> <bytes> - the log of a copy of Conductor for Conductor.Adapters.Shell.start/5. It appends each
# line of its input to <log>. When a line does not fit in <bytes>, it moves <log> to <log>.1 (and so deletes the old
# <log>.1), and writes the line to a new <log>. It cuts a line longer than <bytes> to <bytes>, with its newline. So
# <log> and <log>.1 each hold at most <bytes>, and together at most twice <bytes>. It flushes each line, so a reader
# sees it at once.
# LC_ALL=C: awk counts bytes, not characters.
log=$1
bytes=$2
size=$(wc -c < "$log" 2> /dev/null || echo 0)
LC_ALL=C exec awk -v file="$log" -v max="$bytes" -v size="$size" '
{
  line = (length($0) < max) ? $0 "\n" : substr($0, 1, max - 1) "\n"
  if (size + length(line) > max) {
    close(file)
    system("mv -f \"" file "\" \"" file ".1\"")
    size = 0
  }
  printf "%s", line >> file
  fflush(file)
  size += length(line)
}'
