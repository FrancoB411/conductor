defmodule Conductor.Core.Events.StopChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the Owner must see a change of a Card's open Stop (conductor#83;
  `Conductor.Core.Stops.notices/3`): the Stop has lasted 2 minutes and shows on the Card (`:shown`), it passed its time
  budget and became a Delay (`:delayed`), or it ended after it showed or became a Delay (`:ended`). `:not_acknowledged` alerts the Owner of a Wait that the
  TechLead did not see on its to-do list in time (conductor#275). It holds the id of
  the Stop, so the CommandPicker picks one Command for each change of each Stop, and the text that the Owner sees: the
  `Now:` label of the Card, and for a Delay the comment (`Conductor.Core.Stops.label/2` and `alert/1`).
  """

  @type t :: %__MODULE__{
          card: String.t(),
          stop: pos_integer(),
          change: :shown | :delayed | :ended | :not_acknowledged,
          label: String.t(),
          comment: String.t() | nil
        }

  @enforce_keys [:card, :stop, :change, :label]
  defstruct [:card, :stop, :change, :label, comment: nil]
end
