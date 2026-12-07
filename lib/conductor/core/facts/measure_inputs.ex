defmodule Conductor.Core.Facts.MeasureInputs do
  @moduledoc """
  A Fact that the Measures Sensor reads once for each period whose Performance measures are due (conductor#94;
  `Conductor.Core.Measures`): what Conductor knows of the period only from the outside world. The StateKeeper adds what
  it records itself (the merges, the Stops and the token counts), computes the measures, and saves them.

  - `period`, `from`, `to`: the period, such as `2026-W49`, its start and its end.
  - `histories`: for each Card merged in the period, the Owner's moves of it on the Board and whether the Owner merged
    it, from the Git host's timeline.
  - `owner_messages`: the count of the lines that the Owner typed in the TechLead chat log in the period, or
    `:not_measured` when the log could not be read.
  """

  @type t :: %__MODULE__{
          period: String.t(),
          from: DateTime.t(),
          to: DateTime.t(),
          histories: %{String.t() => %{owner_moves: non_neg_integer(), owner_merged?: boolean()}},
          owner_messages: non_neg_integer() | :not_measured
        }

  @enforce_keys [:period, :from, :to, :histories, :owner_messages]
  defstruct [:period, :from, :to, :histories, :owner_messages]
end
