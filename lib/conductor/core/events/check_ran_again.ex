defmodule Conductor.Core.Events.CheckRanAgain do
  @moduledoc """
  The Event the StateKeeper publishes after a `CardChanged` whose walk stops at a Check that the Owner or the TechLead
  asked to run again (conductor#204). `changed` is that `CardChanged`, and `again` is the time of the newest request,
  in Unix seconds as text. From it the EventBus hands the fix of `changed` to ObanUniqueJob once more, with the time
  added to its fingerprint.

  It is an Event of its own, not a field of `CardChanged`: Lean proves the laws of the CommandPicker on the exact
  shape of `CardChanged` (docs/decisions/0023-commandpicker-laws-with-lynx.md).
  """

  alias Conductor.Core.Events.CardChanged

  @type t :: %__MODULE__{card: String.t(), changed: CardChanged.t(), again: String.t()}

  @enforce_keys [:card, :changed, :again]
  defstruct [:card, :changed, :again]

  @doc "The Event that follows `changed` when the walk names a request to run its stopping Check again; or none."
  @spec of([CardChanged.t()], map()) :: [t()]
  def of([%CardChanged{card: card} = changed], %{again: at}),
    do: [%__MODULE__{card: card, changed: changed, again: at}]

  def of(_changed, _walk), do: []
end
