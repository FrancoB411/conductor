# Each Sensor Reads on Its Own Poller, and the Clock Ticks Each Second

**Status:** accepted. The Owner approved card 205 on Fri 2026-12-04, from the design review of card 145. The TechLead
decided its open question, the Clock each second, on Sat 2026-12-05 (conductor#205).

## Context

One Poller pass read the Board, then the Engineers, then the dependencies, then the time, in one process. A Gitea
error stopped the pass, and one slow Gitea call held back the Clock and every other Fact, so the StateKeeper measured
each Stop late. No one saw a Sensor that failed for an hour. The guide designed independent Sensors
(`guides/architecture/loop-and-state.md`, section 3), and the build had not made them.

## Decision

1. **One Poller for each Sensor.** The board reconcile, the Engineers Sensor and the dependencies of the GitHost
   Sensor each read every 10 seconds on a Poller of their own, under the supervisor of the work
   (`Conductor.Inputs.PollerPass`).
2. **A time limit for each read.** The Poller stops a read that runs past 60 seconds (Periodic's `:timeout`).
3. **The Clock each second, on its own Poller.** A Clock at the end of a pass waits on the reads before it. The
   StopRecorder writes only the changed Stops, so one Clock Fact each second costs one StateKeeper call.
4. **The StateKeeper counts the failed reads.** At the end of each read of a pull Sensor, the Poller's telemetry sends
   one `SensorRead` Fact (`Conductor.Inputs.SensorReads`): `ok`, `timeout` or `error`. Two failed reads in a row make
   the Sensor unreachable, and the Owner's to-do list names it. One read that ends takes it off.

## Alternatives

- **One pass that catches each Sensor's error.** Rejected: a slow read still holds the Clock and the reads after it.
- **A time limit inside the job, with `Task.yield`.** Rejected: Periodic already stops a job at its `:timeout`, and its
  telemetry already gives the end of each read, so no new timer is needed.
- **The Clock at the end of each read of the Board.** Rejected: it waits on that read, and the guide says that no
  read stops the Clock.

## Consequences

- The writes of the Stops of one Clock Fact must end within 6 seconds, the Clock's interval plus the 5-second call
  timeout, not 15 seconds ([0026](0026-record-stops-before-checks.md)).
- A crash of a read logs its error, as a crash of the pass did. The next tick reads again.
- The counts live in memory only: after a restart each Sensor is reachable until two of its reads fail again.
