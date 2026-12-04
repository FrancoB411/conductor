defmodule Conductor.Core.Events.WorkEnded do
  @moduledoc """
  The Event the StateKeeper publishes when the work of a Card ends (conductor#58): the Card got to Done (`why: :done`),
  or the Owner took it off the Board (`why: :off_board`). It also holds whether the Card's Engineer runs, as the
  newest `Engineers` Fact names it.

  The StateKeeper publishes it when the work ends, and again when a later `Engineers` Fact first names a running
  Engineer of the Card, such as the first Poller pass after a restart. The CommandPicker picks the Stop Command from it
  when the Engineer runs (`Conductor.Core.CommandPicker.stop/1`), and for a Card off the Board the EventBus first cancels
  the queued Commands of the Card.
  """

  @type t :: %__MODULE__{card: String.t(), why: :done | :off_board, engineer?: boolean()}

  @enforce_keys [:card, :why, :engineer?]
  defstruct [:card, :why, :engineer?]
end
