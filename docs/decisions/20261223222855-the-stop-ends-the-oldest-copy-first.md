# The Stop Ends the Oldest Copy First

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead picked the order in
[card 739: "conductor stop" ends both copies of Conductor, instead of letting the old copy take over again in the 5 minutes after a Deploy](https://git.dendral.net/dendral/conductor/issues/739).
It changes the stop of
[systemd runs Conductor and its root step](20261220194602-systemd-runs-conductor-and-its-root-step.md).

## Context

`conductor stop` ended only the copy that holds the Lock. In the 5 minutes after a Deploy, the old copy watches the new
one. It saw the free Lock, took it, and worked on. It also wrote the good new commit to `deploy-failed`.

## Decision

1. **The stop ends each copy, the oldest first.** It waits until one copy is gone before it ends the next. The copy
   that watches is older than the copy that holds the Lock, so the watcher ends first.
2. **A standby ends after the copy that deploys it.** A standby is younger. When it ended first, the deploying copy
   would record a failed Deploy.
3. **The stop looks again until no copy runs.** So it also ends a standby that a Deploy starts during the stop.
4. **The stop fails when a copy is left after 60 seconds.** It names the copy, and leaves each younger copy running.
5. **The command checks the result itself.** `systemctl stop` can exit 0 when the stop of the unit fails.
6. **The stop reads only the program of a process.** The command line of the tmux server names the release too, and its
   end would end every session.

## Alternatives

- **A file that tells the watcher not to take over.** Rejected: a file that stays after a crash would switch off the
  RollBack.
- **End both copies at the same time.** Rejected: the watcher may see the free Lock before it ends.
- **Read the watcher from the Lock file.** Rejected: at a hand-over the file can still name the old copy, and a standby
  needs the other order.

## Consequences

- "Conductor stopped" is true, and a stop writes no commit to `deploy-failed`.
- The RollBack after a real crash stays as it was.
- The new command reaches the machine when the Owner runs the one-time setup again.
