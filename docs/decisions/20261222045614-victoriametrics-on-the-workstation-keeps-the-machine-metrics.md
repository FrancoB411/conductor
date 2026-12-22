# One VictoriaMetrics on the Workstation Keeps the Metrics of Each Machine

**Date:** Sun 2026-12-20

**Status:** accepted. The Owner chose to extend Conductor, with VictoriaMetrics as the store of the
machine metrics, and with no Grafana, vmalert or Alertmanager. The TechLead wrote the design in
[card 668: Conductor's root setup runs VictoriaMetrics and node_exporter on Workstation-1](https://git.dendral.net/dendral/conductor/issues/668).

## Context

On 2026-12-21 the server ran out of memory, and the Git host stalled for minutes. No part of the platform recorded
memory over time, so nobody saw it before. The tailnet policy denies the workstation every port of the server, and lets
the server reach the workstation.

## Decision

1. **The store runs on the workstation, and the server sends its metrics to it.** The one-time setup builds
   VictoriaMetrics and node_exporter from Conductor's flake, as it builds Podman. It installs the units
   `conductor-metrics` and `conductor-node-exporter`. The store keeps 30 days.
2. **Each unit runs as a user of its own with no rights.** systemd makes that user (`DynamicUser`). VictoriaMetrics
   takes data from another machine, so it runs neither as root nor as the Conductor user.
3. **The setup reads the Tailscale address of the machine.** With no address, it warns, and the store listens on
   localhost only. So a machine with no Tailscale still runs Conductor.

## Alternatives

- **The store on the server.** The server is the machine that runs out of memory, and the workstation cannot reach it.
- **A hosted store.** The Owner wants no new outside service.

## Consequences

- A metrics unit that fails does not stop Conductor. `conductor status` names the state of both units.
- When the Tailscale address of the workstation changes, the Owner runs the one-time setup again.
- VictoriaMetrics asks for no password: the tailnet policy decides which machine reaches port 8428.
- `off` keeps the stored metrics.
