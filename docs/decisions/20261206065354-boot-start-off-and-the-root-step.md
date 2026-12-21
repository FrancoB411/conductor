# The Developer Can Turn the Boot Start Off, and make start Names Its Root Step

**Status:** superseded: [systemd runs Conductor and its root step](20261220194602-systemd-runs-conductor-and-its-root-step.md) (conductor#622). Was: accepted. The TechLead chose option A of the Engineer's question on
[card 293: The developer sees the root step of the boot start, and can turn the boot start off](https://git.dendral.net/dendral/conductor/issues/293)
(2026-12-06). This record adds two steps to [the start at boot](20261205203757-start-at-boot-from-a-systemd-user-unit.md),
and keeps its design.

## Context

Each `make start` installs and enables the systemd user unit of
[the start at boot](20261205203757-start-at-boot-from-a-systemd-user-unit.md). The unit starts at boot only when
lingering is on for the user, and nothing told the developer so. A developer who did not want the boot start had no
way to turn it off: the next `make start` enabled the unit again. The Owner asked: "would we give the dev using it a
way to configure whether they want it to autostart or not?"

## Decision

1. **`make start` names the root step.** After it enables the unit, it reads `loginctl show-user <user> -p Linger`.
   When lingering is off, it prints `sudo loginctl enable-linger <user>` and why. It runs no sudo and prints no
   setting.
2. **`make boot-off` turns the boot start off, and a marker keeps it off.** It writes `~/conductor/boot-off` first,
   then disables and deletes the unit. While the marker is there, `make start` installs no unit and says so.
3. **`make boot-on` turns it on again.** It deletes the marker and installs the unit as `make start` does.
4. **The two targets run a Mix task, `mix conductor.boot off|on`,** in the devShell of the copy, as `make start` runs
   `mix conductor.start`. The logic stays in `Conductor.Start.Boot`, beside the install.

## Alternatives

- **An opt-in install script and a second unit file** (the first text of card 293). It duplicates the install of the
  start at boot, and a `--remove` would not hold: the next `make start` enables the unit again.
- **A setting in `~/conductor/.env`.** A file whose presence is the choice needs no parse, and `make boot-off` writes
  it, so the developer edits no file.
- **A shell script for the two targets.** [A shell script stays only on the allowed list](20261205053910-shell-scripts-on-an-allowed-list.md).

## Consequences

- A boot start that does not work because lingering is off shows its fix in the output of each `make start`.
- The marker lives in the Conductor home, so a Deploy to Green or a new run copy keeps the choice.
