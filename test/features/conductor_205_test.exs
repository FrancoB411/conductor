defmodule Conductor.Features.Conductor205Test do
  # Pending stubs of card 205: a slow or failing Sensor never holds up the other Sensors, and the Owner sees a Sensor
  # that cannot read as unreachable. The Card turns each stub into a Cabbage test first, then builds until it passes
  # (conductor#138). The Clock's own loop is the Card's open question.
  use Conductor.PendingFeature, file: "conductor-205.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/205
  # Design: guides/architecture/loop-and-state.md#3-sensors (line 65), "Sensors run independently", and
  # guides/architecture/loop-and-state.md#6-timers (line 137), the "Poll loop" row.
  # Build: lib/conductor/inputs/poller_pass.ex and lib/conductor/runtime/poller.ex run one Periodic child for each pull
  # Sensor, each with its time limit (Periodic's :timeout and on_overlap: :ignore); a SensorRead Fact (ok, timeout or
  # error) in lib/conductor/core/facts/.
  # Prove: given a stand-in GitHost whose read sleeps past the limit, when a pass runs (Periodic.Test.sync_tick), then
  # the StateKeeper gets a timeout Fact for the GitHost, and the Clock Fact and the Engineers Facts arrive on time.
  # Capacity: none. Laws: none.
  @tag card: 205
  pending "A slow Gitea read does not hold the Clock"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/205
  # Design: guides/architecture/loop-and-state.md#3-sensors (line 65): "When a Sensor fails two reads in a row, the
  # Conductor records that Sensor as unreachable".
  # Build: the StateKeeper counts the failed reads of each Sensor from the SensorRead Facts and records unreachable at
  # two in a row; lib/conductor/inputs/api/queries/to_do.ex lists each unreachable Sensor for the Owner.
  # Prove: given the test Board Sensor fails two reads in a row, when the second read fails, then the StateKeeper
  # records the Board Sensor as unreachable and the Owner's to-do list names it; one good read makes it reachable again.
  # Capacity: one count for each Sensor, so the store is bounded by the number of Sensors. Laws: none.
  @tag card: 205
  pending "Two failed reads make a Sensor unreachable"
end
