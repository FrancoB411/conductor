defmodule Conductor.Core.Facts.Clock do
  @moduledoc """
  A Fact the Clock Sensor reads each second, on its own Poller (conductor#205): the time now
  (guides/architecture/boundary.md, rule 8). The StateKeeper records the Stops of each Card at this time (conductor#53).
  """

  @type t :: %__MODULE__{now: DateTime.t()}

  @enforce_keys [:now]
  defstruct [:now]
end
