defmodule Conductor.Core.Events.BuildQueue do
  @moduledoc """
  The Event the StateKeeper publishes at each `Engineers` Fact (conductor#203; guides/architecture/card-lifecycle.md,
  "Which Card gets an Engineer"): the Cards in Build that wait for an Engineer, the top Card of the Build column first,
  how many Engineers run, and the Engineer limit that the Owner saved. A Card waits when its Stage is Build, no Engineer
  runs on it, and Conductor has not started one for it yet. From it the CommandPicker picks the start of the Engineer of
  each top waiting Card while fewer Engineers than the limit run (`Conductor.Core.CommandPicker.admit/1`).

  `starting` holds each Card in Build whose Engineer Conductor starts, but that no `Engineers` Fact names yet: its start
  waits or runs in ObanUniqueJob, or ran after the newest `Engineers` Fact (conductor#472). Such a Card has no Stop
  while its Engineer starts (`Conductor.Core.Stops`).
  """

  @type t :: %__MODULE__{
          waiting: [String.t()],
          running: non_neg_integer(),
          limit: pos_integer(),
          starting: [String.t()]
        }

  @enforce_keys [:waiting, :running, :limit]
  defstruct [:waiting, :running, :limit, starting: []]
end
