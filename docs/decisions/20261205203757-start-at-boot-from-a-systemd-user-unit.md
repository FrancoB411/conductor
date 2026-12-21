# Conductor Starts at Boot From a systemd User Unit That make start Installs

**Status:** superseded: [systemd runs Conductor and its root step](20261220194602-systemd-runs-conductor-and-its-root-step.md) (conductor#622). Was: accepted. The TechLead chose the systemd user unit in
[card 215: Conductor starts by itself when the workstation boots](https://git.dendral.net/dendral/conductor/issues/215)
(comment of 2026-12-05). The Engineer of card 215 chose items 2 and 3. The Owner checks them at the pull request
review. This record adds the start at boot to [0009](0009-start-command.md).

## Context

A restart of the workstation stopped Conductor until a person ran `make start`. The workstation runs systemd as PID 1,
and lingering is on for Conductor's user, so the user's systemd starts at boot with no login.

## Decision

1. **A systemd user unit runs `make start`.** `priv/systemd/conductor.service` runs `make start` in the run copy,
   `~/conductor/blue`. `make start` reads `~/conductor/.env`, so the unit names no setting and no secret. When a copy
   holds the Lock, `make start` names it and starts nothing.
2. **Each `make start` installs and enables the unit.** `Conductor.Start.Boot` copies the unit of the run copy to
   `~/.config/systemd/user/` and runs `systemctl --user daemon-reload` and `enable`. So no person installs it, and a
   change of the unit reaches the workstation at the next start. With no systemd, the start warns and goes on.
3. **The unit tries again, and stops nothing.** A start before the Git host answers fails: systemd tries again after
   30 s, at most 10 times in 10 minutes. `KillMode=process`: a stop or a restart of the unit ends `make start` only,
   never the tmux server of Conductor and of the Engineers.

## Alternatives

- **The `[boot] command` of `/etc/wsl.conf`.** It needs root, runs as root, and has no retry and no journal.
- **A hand step for the Owner.** The Card planned one. The start installs the unit with the same effect, and with no
  step to forget.

## Consequences

- The journal of the unit holds the output of each start at boot: `journalctl --user -u conductor`.
- The first start at boot after a reboot is the smoke test of card 215.
