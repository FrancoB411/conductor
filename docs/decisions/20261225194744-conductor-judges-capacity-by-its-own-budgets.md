# Conductor Judges Capacity by Its Own Budgets

**Date:** Sun 2026-12-20

**Status:** accepted. The Owner asked for a budget for each capacity signal, and chose Conductor's own rule. The
TechLead wrote the design in
[card 669: Conductor reads each machine's memory, swap, disk and load every 10 minutes against a budget, and warns the TechLead at 80% of it, instead of a server that runs out of memory unseen](https://git.dendral.net/dendral/conductor/issues/669).

## Context

On 2026-12-21 the server had 173 MB of memory free, and the Git host stalled for minutes. Nobody got a warning. The
[store of the machine metrics](20261222045614-victoriametrics-on-the-workstation-keeps-the-machine-metrics.md) then kept
the numbers, but nobody compared them with a limit.

## Decision

1. **The budgets are one list in the config.** The Capacity Sensor reads the store every 10 minutes, and
   `Conductor.Core.Capacity` compares each signal with its budget.
2. **The TechLead hears first.** A signal at 80% of its budget, or with a trend that crosses it within 24 hours, goes on
   the TechLead's to-do list. The Owner hears only of a signal past its budget.
3. **One message for each crossing.** A signal past its budget stays so until it falls under 90% of it, so a noisy
   load sends no row of messages. The Action log keeps the time of each message and of each fall back. So a Deploy
   sends no second message, and a new crossing always sends its own.
4. **The start budget of the load is 1.5 for each CPU thread.** The TechLead chose it on 2026-12-25. The load of
   Workstation-1 passes 0.9 in normal work, while several Engineers and CI run.
5. **A trend needs samples of 12 hours.** The first minutes of a new container would else give a false warning.

Rejected alternative:

- **vmalert and Alertmanager.** They give a second path of alerts next to Conductor's to-do lists.

## Consequences

- A TechLead that does not read a warning gives no `not-acknowledged` item: the Owner hears of the signal past its budget.
- After a restart, Conductor types each open warning into the TechLead's session once more.
- A machine that sends no count of its CPU threads has no load signal. An item on the TechLead's list says so.
