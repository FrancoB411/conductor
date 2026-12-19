defmodule Conductor.Core.Events.StopChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the Owner must see a change of a Card's open Stop (conductor#83;
  `Conductor.Core.Stops.notices/3`): the Stop has lasted 2 minutes (`:shown`), it passed its time budget and became a
  Delay (`:delayed`), or it ended after it showed or became a Delay (`:ended`). `:not_acknowledged` alerts the Owner of
  a Wait that the TechLead did not see on its to-do list in time (conductor#275). It holds the id of the Stop, so the
  CommandPicker picks one Command for each alert of each Stop, and for an alert the text of the message to the Owner
  (`Conductor.Core.Stops.alert/1`). The Progress page loads its state again at each one (conductor#182). A notice of a
  Stop also names its Cause and who ends it (`Conductor.Core.Stops.ender/1`), so the CommandPicker restarts an Engineer
  that lost its login when Conductor ends its Stop (conductor#564); both are nil for a Wait of the to-do list.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          stop: pos_integer(),
          change: :shown | :delayed | :ended | :not_acknowledged,
          comment: String.t() | nil,
          cause: String.t() | nil,
          ender: String.t() | nil
        }

  @enforce_keys [:card, :stop, :change]
  defstruct [:card, :stop, :change, comment: nil, cause: nil, ender: nil]
end
