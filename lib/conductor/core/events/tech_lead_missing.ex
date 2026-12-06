defmodule Conductor.Core.Events.TechLeadMissing do
  @moduledoc """
  The Event the StateKeeper publishes when an `Engineers` Fact first says that the TechLead's session is missing
  (conductor#291): none ran at the last Fact, or Conductor just started. The CommandPicker picks `StartTechLead` from
  it.

  `since` names this absence: the time of the Clock, in Unix seconds, when the StateKeeper first saw it. So
  ObanUniqueJob runs one start for each absence, also after a restart of Conductor, and never a start for each Poller
  pass while the TechLead is missing.
  """

  @type t :: %__MODULE__{since: String.t()}

  @enforce_keys [:since]
  defstruct [:since]

  @typedoc "What the StateKeeper last saw of the TechLead's session: nil before the first Fact that looked."
  @type mark :: :running | :missing | nil

  @doc """
  The new mark and the Events when the last Fact gave `was` and the new one gives `now`, at the Clock time `at` (Unix
  seconds, or nil before the first Clock Fact): one Event when the session is missing and was not. With no time, it
  keeps the old mark, so the next Fact gives the Event.
  """
  @spec of(mark(), mark(), integer() | nil) :: {mark(), [t()]}
  def of(was, :missing, at) when was != :missing and is_integer(at),
    do: {:missing, [%__MODULE__{since: Integer.to_string(at)}]}

  def of(was, :missing, nil), do: {was, []}
  def of(_was, now, _at), do: {now, []}
end
