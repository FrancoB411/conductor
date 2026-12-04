defmodule Conductor.Core.Facts.Clock do
  @moduledoc """
  A Fact the Clock Sensor reads on each Poller pass: the time now (guides/architecture/boundary.md, rule 8). The
  StateKeeper records the Stops of each Card at this time (conductor#53).
  """

  @type t :: %__MODULE__{now: DateTime.t()}

  @enforce_keys [:now]
  defstruct [:now]
end
