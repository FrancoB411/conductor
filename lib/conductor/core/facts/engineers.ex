defmodule Conductor.Core.Facts.Engineers do
  @moduledoc """
  A Fact the Engineers Sensor reads on each Poller pass: the `Engineer` of each running session (conductor#53). A Card
  that has no Engineer in the list has no running session.
  """

  alias Conductor.Core.Facts.Engineer

  @type t :: %__MODULE__{engineers: [Engineer.t()]}

  @enforce_keys [:engineers]
  defstruct [:engineers]
end
