# systemd Runs Conductor as Its Own User, and Its Root Step Repairs the Root Setup at Each Start

**Date:** Sun 2026-12-20

**Status:** accepted. The Owner asked for one command that starts Conductor as its own user, and the TechLead wrote
the design in
[card 622: The Owner starts and stops Conductor with the command conductor, and systemd repairs its root setup at each start](https://git.dendral.net/dendral/conductor/issues/622).
It replaces [the start at boot from a systemd user unit](20261205203757-start-at-boot-from-a-systemd-user-unit.md) and
[make boot-off and the lingering step](20261206065354-boot-start-off-and-the-root-step.md).

## Context

On Sun 2026-12-20 the workstation rebooted at 2:01 AM, and no TechLead and no Engineer ran for 7 hours. The user unit
started Conductor, but its PATH had no `~/.local/bin`, the folder of `claude`. So each session failed with exit 127.
At 8:37 AM another repo's script deleted the sudo rule and the helper that each Engineer's start needs. Only the
Owner could install them again, by hand. No command stopped Conductor.

## Decision

1. **A system unit runs Conductor.** The one-time setup, `sudo scripts/setup-session-helper.sh on <conductor user>`,
   installs `/etc/systemd/system/conductor.service` with `User=` the Conductor user. Its PATH holds `~/.local/bin`. It
   runs `scripts/start.sh` of the copy Blue, as the user unit did. It needs no lingering.
2. **A root step repairs the root setup at each start.** `ExecStartPre=+` runs the root step as root: it installs each
   part that is missing or changed. These parts are the group, the helper, the Podman pin, the sudo rule and the
   command. It runs only from the root-owned copy in `/usr/local/lib/conductor`, so no file that the Conductor user
   can write runs as root. A change of that copy reaches the machine when the Owner runs the one-time setup again.
3. **A thin command wraps systemctl.** `/usr/local/bin/conductor` runs `start`, `stop` and `status`. `start` reloads a
   running unit, so each start runs the root step and the start again. `stop` ends the release of the copy that holds
   the Lock, and `KillMode=process` keeps each tmux session. The sudo rule lets the Conductor user, and so the
   TechLead, run these commands.
4. **One Setting names the AI Coding Tool's program.** `AI_TOOL_PROGRAM` holds its full path; with none, PATH finds
   `claude`. Each start runs it with `--version`, and stops when it does not run.

## Alternatives

- **Fix the PATH of the user unit only.** Nothing repairs the root files, and no command stops Conductor.
- **An own program that starts and stops processes.** It copies what systemctl does.
- **Docker Compose.** A container cannot make Linux users or sudo rules on the host.

## Consequences

- A reboot or a stray script stops the Engineers only until the next start.
- `make boot-off`, `make boot-on`, `mix conductor.boot` and `Conductor.Start.Boot` go. To turn the start at boot off,
  the Owner runs `sudo systemctl disable conductor`.
- A start by systemd opens no browser. The start writes the address of the start page into the journal of the unit,
  and `conductor start` prints the lines of its start.
- `conductor status` names no port: `config/config.exs` stays the one home of each port.
- Conductor no longer shares the helper and its sudo rule with another repo's script.
