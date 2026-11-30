# 0007: For Now, the TechLead's Own Copy of Conductor Runs the Poller on the Owner's Laptop

**Date:** Sun 2026-11-29

**Status:** replaced by [0012](0012-workstation-home-with-nix.md). It was temporary. It replaces item 8 of [0005](0005-engineer-start.md) ("Only production runs the reconcile") until Conductor has its own start command and a permanent home. Then a new record replaces this one. [0009](0009-start-command.md) replaces the hand start of item 1 and the hand folder step of item 3 with `make start`.

## Context

Card 20 (`dendral/conductor#20`) merged on Sun 2026-11-29 at 1:40 AM EST, but no copy of Conductor ran the Poller, so Conductor started no Engineer and moved no Card. Conductor has no production deploy and no start command yet. The Owner develops the harness on the laptop, and a harness restart must not stop Conductor.

## Decision

1. **The TechLead runs one copy of Conductor on the Owner's laptop, with the Poller on.** The copy runs as the Linux user `dendral-session`, in the `tmux` session `conductor`, with `BOARD_POLLER_ENABLED=true PORT=4010 iex -S mix phx.server`, from a clone of master in the TechLead's scratchpad folder (`/tmp/claude-1003/...`). The TechLead started it on Sun 2026-11-29 at 10:46 AM EST.
2. **Only this copy runs the Poller.** Each other copy, the Owner's included, keeps `BOARD_POLLER_ENABLED` unset. Two copies with the Poller on would each start an Engineer on the same Card, because the guard of 0005 is a `tmux` session on one machine.
3. **The Engineer folder is set by hand after the start.** `/var/lib/conductor` needs root on the laptop, so the TechLead sets `folder` of `Conductor.Adapters.Engineer.ClaudeCode` to `engineers/` in the same scratchpad folder, with `Application.put_env/3` at the `iex` prompt. The Adapter reads its config at each start, so the value holds until Conductor stops. `# shortcut:` a hand step after each start; the start command reads the folder from the environment.
4. **The Engineers run as `dendral-session` too.** Each Engineer is a `tmux` session `card-<repo>-<n>` of the same user, in a clone under that `engineers/` folder.

## Consequences

- Conductor moves real Cards now: card 19 (`dendral/conductor#19`) got its Engineer at 10:52 AM EST, with no hand start.
- A harness restart does not stop Conductor. It can reset the TechLead, so the TechLead's memory names this copy, and a new TechLead runs `tmux ls` before it starts a second copy.
- A laptop restart stops Conductor and every Engineer. Nobody restarts them on their own. The TechLead starts Conductor again in the same way and sets the folder again.
- **A zombie session:** a `tmux` session `conductor` or `card-<repo>-<n>` under `dendral-session` that nobody remembers comes from this record. Before you stop `conductor`, check that no other copy must take the Poller. Before you stop a `card-<repo>-<n>` session, check its Card: an open Card in Build needs its Engineer.
- This record ends when a new record gives Conductor its own start command and its permanent home, on the laptop beside the harness or on the workstation.
