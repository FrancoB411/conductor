# 0036: The Server Log of Each Copy Rotates at 10 MB, With One Old Log

**Date:** Fri 2026-12-04

**Status:** accepted. The Engineer of conductor#110 made these choices. The Owner checks them at the pull request
review. This record replaces the consequence of [0028](0028-blue-green-deploy.md) that says the build log of a running
standby grows until conductor#110 rotates it.

## Context

A Deploy starts the server of a copy with its output on the build log of the copy, `build-<copy>.log`. The log grows
with the uptime of the copy, and only the next Deploy of the copy writes it new. With no merges, it grows with no
bound. Rule 4 of [capacity.md](../../guides/architecture/capacity.md) asks for a bound after 30 days.

The server runs in a session of its own, so it outlives the copy of Conductor that started it. A writer of the log
must outlive that copy too.

## Decision

1. **A small script rotates the log.** `start-copy.sh` pipes the server's output to `rotate-log.sh`, a `sh` loop
   in a session of its own. The shell's `read` takes one line at a time from the pipe. When a line does not fit in
   `log_bytes`, it moves the log to `<log>.1` and writes a new log. It cuts a line longer than `log_bytes`. When the
   build output of the Deploy is over `log_bytes`, it keeps the last `log_bytes` of it in `<log>.1` first.
2. **One old log, and 10 MB each.** `log_bytes` is 10 MB, so the two logs of a copy hold at most 20 MB, and the logs
   of both copies 40 MB, under the 100 MB of rule 5.
3. **A Deploy deletes the old log.** Each Deploy writes the files of its copy new, the old log too.

## Alternatives

- **logrotate with `copytruncate`.** It needs a schedule and a config outside Conductor, and it loses the lines
  between its copy and its truncate.
- **An Elixir process that writes the log.** The server outlives the copy of Conductor, but the process does not.
  When the old copy stops after a hand-over, the server loses its reader.
- **An `awk` program.** mawk, the awk of Debian and of CI's image, reads a pipe in blocks. It held the lines of a
  server that kept running, so the log stayed empty. gawk reads line by line, so the tests passed on a workstation.
- **`rotatelogs` or `multilog`.** Neither is on the machine or in the CI image.

## Consequences

- The build output and the first server lines move to the old log after 10 MB, and leave it after 20 MB.
- The script writes each line at once, so a reader of the log sees the server's lines as they come.
