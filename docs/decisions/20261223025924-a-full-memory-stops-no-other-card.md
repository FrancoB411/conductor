# The Unit conductor Keeps Running When the Kernel Ends One Engineer's Process

**Status:** accepted. The TechLead picked this option in
[card 705: Conductor keeps running when the kernel ends one Engineer's process that uses too much memory, instead of systemd stopping Conductor with it](https://git.dendral.net/dendral/conductor/issues/705).
The Owner approved the Card with the move into Build.

## Context

The session of each Engineer runs in the group of the unit `conductor`. On 2026-12-22 one test of an Engineer used
38 GB, and the kernel ended its process. The unit had `OOMPolicy=stop`, the default of systemd. So systemd stopped
Conductor and started it again about one minute later. One Card's test stopped the work of every Card.

## Decision

The unit sets `OOMPolicy=continue`. When the kernel ends a process of the group, systemd keeps the unit running. This
matches `KillMode=process`: the unit already treats each session as separate from Conductor.

## Alternatives

- **A memory limit for each Card.** Rejected: it needs a memory budget for each Card. With `OOMPolicy=stop`, Conductor
  still stops when a Card reaches its limit.
- **A group of its own for each session.** Rejected for now: it changes how each session starts.

## Consequences

- A memory fault of one Engineer ends only the process that the kernel picks. Conductor and the other Cards go on.
- One Engineer can still fill the memory of the workstation, because no limit exists.
- When the kernel ends the release of Conductor itself, this setting does not help.
- The setting reaches the workstation when the Owner runs the one-time setup again.
