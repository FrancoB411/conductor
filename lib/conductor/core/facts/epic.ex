defmodule Conductor.Core.Facts.Epic do
  @moduledoc """
  A Fact the GitHost Sensor reads (conductor#201, conductor#425; guides/architecture/card-lifecycle.md, "Epic done"):
  the Epic of the milestone that holds the Card, as `<repo>#m<id>` (nil for no milestone and for a plain milestone),
  whether that milestone is open, the Scenarios of its newest
  Feature (nil when the Feature is not well formed), the rules of a well-formed Feature that it breaks, and the Epic
  test on the newest commit of the Card's pull request (nil before the Card has one). `Conductor.Core.Epic` reads each
  part. The StateKeeper keeps it as the Card's `:epic` Fact.
  """

  alias Conductor.Core.Epic

  @type t :: %__MODULE__{
          card: String.t(),
          epic: String.t() | nil,
          open?: boolean(),
          scenarios: [Epic.scenario()] | nil,
          problems: [String.t()],
          test: Epic.test() | nil
        }

  @enforce_keys [:card]
  defstruct [:card, :epic, :scenarios, :test, open?: false, problems: []]
end
