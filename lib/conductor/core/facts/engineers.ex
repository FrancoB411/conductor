defmodule Conductor.Core.Facts.Engineers do
  @moduledoc """
  A Fact the Engineers Sensor reads on each Poller pass: the `Engineer` of each running session (conductor#53). A Card
  that has no Engineer in the list has no running session.

  `tech_lead` tells whether the TechLead's session runs (conductor#291): `:running`, `:missing`, or nil when Conductor
  starts no TechLead (`TECH_LEAD=off`), so the Sensor did not look.

  `tech_lead_line` is the state of the TechLead's session from its state line, as an `Engineer` of the key
  `tech-lead` (conductor#275), or nil when no TechLead session runs: Conductor reads from it whether the TechLead is
  between turns and which to-do list it read.
  """

  alias Conductor.Core.Facts.Engineer

  @type t :: %__MODULE__{
          engineers: [Engineer.t()],
          tech_lead: :running | :missing | nil,
          tech_lead_line: Engineer.t() | nil
        }

  @enforce_keys [:engineers]
  defstruct [:engineers, tech_lead: nil, tech_lead_line: nil]
end
