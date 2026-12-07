defmodule Conductor.Core.Facts.Engineers do
  @moduledoc """
  A Fact the Engineers Sensor reads on each Poller pass: the `Engineer` of each running session (conductor#53). A Card
  that has no Engineer in the list has no running session.

  `tech_lead` tells whether the TechLead's session runs (conductor#291): `:running`, `:missing`, or nil when Conductor
  starts no TechLead (`TECH_LEAD=off`), so the Sensor did not look.

  Each `Engineer` holds its Card and its session only: the StateKeeper adds the state of the session from its hooks
  (conductor#121).
  """

  alias Conductor.Core.Facts.Engineer

  @type t :: %__MODULE__{
          engineers: [Engineer.t()],
          tech_lead: :running | :missing | nil
        }

  @enforce_keys [:engineers]
  defstruct [:engineers, tech_lead: nil]
end
