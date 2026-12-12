defmodule Conductor.Core.Events.ToDoChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the TechLead's to-do list got a new item that needs the TechLead to act
  and the TechLead's session is between turns (conductor#275, `Conductor.Core.ToDoReads`). The CommandPicker picks `TellTechLead` from it, which types the
  whole list into the TechLead's session.

  It holds the list's fingerprint (`Conductor.Core.ToDo.fingerprint/1`), so ObanUniqueJob types each list once, also
  after a restart; the count of its items; its items, one numbered block for each (`Conductor.Core.ToDo.text/1`); and the time of the
  Clock Fact that saw it, as text, since no Command reads the time.
  """

  @type t :: %__MODULE__{
          fingerprint: String.t(),
          count: pos_integer(),
          text: String.t(),
          at: String.t()
        }

  @enforce_keys [:fingerprint, :count, :text, :at]
  defstruct [:fingerprint, :count, :text, :at]
end
