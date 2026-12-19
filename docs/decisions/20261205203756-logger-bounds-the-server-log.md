# Logger's File Handler Bounds the Server Log, and No Script Rotates It

**Status:** accepted. The Owner approved the replacement of `rotate-log.sh` in
[card 215: Conductor starts by itself when the workstation boots](https://git.dendral.net/dendral/conductor/issues/215)
("Add the replacement with shortcut tags now", 2026-12-05). The Engineer of card 215 chose items 2 and 3. The Owner
checks them at the pull request review. This record replaces [The server log rotates](20261204153048-server-log-rotates.md).

## Context

`start-copy.sh` piped the whole output of a copy's server to `rotate-log.sh`, a `sh` loop that rotated the build log at
10 MB. The loop departed from the rule "no new shell scripts" (card 227 kept it with a shortcut tag). The old record
rejected an Elixir writer because the server outlives the copy that starts it. But the server itself is a release of
Elixir: its own Logger can write and rotate its log, and it lives as long as the server.

## Decision

1. **Logger writes the server log.** `config/runtime.exs` gives Logger's default handler of each copy, OTP's
   `logger_std_h`, the file `~/conductor/server-<copy>.log`, with `max_no_bytes` of 10 MB (the `log_bytes` of Deploy),
   `max_no_files` of 1 and `compress_on_rotate`. So the two server logs of a copy hold at most 20 MB, and those of both
   copies 40 MB.
2. **The build log keeps the server's other output.** `start-copy.sh` appends the server's output to the build log of
   the copy, with no pipe and no second process. Logger writes nothing there, so the build log gets only the lines
   before Logger starts and the last words of a crash. A Deploy keeps the last 10 MB of the build output.
3. **The journal keeps the output of the start at boot.** The unit of
   [the start at boot](20261205203757-start-at-boot-from-a-systemd-user-unit.md) writes the output of `make start` to
   the journal of systemd, which journald bounds.

## Alternatives

- **`systemd-cat` for the server's output.** It sends each line to the journal, but CI and a container have no
  systemd, and the server's Logger already writes almost all of it.
- **No output of the server.** A crash before Logger starts would leave no trace; the failed-commit file reads the end
  of the build log.

## Consequences

- `rotate-log.sh` and its line of `config/shell-scripts.allowed` are gone, and so is the shortcut tag `sc-2e9fbbc9`.
- The tmux session of the copy that `make start` starts shows no Logger line: its log is `~/conductor/server-blue.log`.
- A new `IO.puts` in a running server adds to the build log, which only the next Deploy writes new. Server code logs
  with Logger.
