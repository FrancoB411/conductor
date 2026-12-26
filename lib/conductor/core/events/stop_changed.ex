defmodule Conductor.Core.Events.StopChanged do
  @moduledoc """
  The Event the StateKeeper publishes when the Owner must see a change of a Card's open Stop (conductor#83;
  `Conductor.Core.Stops.notices/3`): the Stop has lasted 2 minutes (`:shown`), it passed its time budget and became a
  Delay (`:delayed`), or it ended after it showed or became a Delay (`:ended`). `:not_acknowledged` alerts the Owner of
  the items that the TechLead did not see on its to-do list in time (conductor#275): its `card` is `tech-lead`, it has no
  Stop, and `at` is the time of its Clock Fact. An alert holds the one act that it asks of the Owner (`act`,
  `Conductor.Core.Stops.act/2`), the title of its Card (nil when no Fact names it) and the text of the message
  (`Conductor.Core.Stops.alert/1`), conductor#782. The Progress page loads its state again at each one (conductor#182). A notice of a
  Stop also names its Cause and who ends it (`Conductor.Core.Stops.ender/1`), so the CommandPicker restarts an Engineer
  that lost its login when Conductor ends its Stop (conductor#564); a Wait of the to-do list waits on the Owner. It holds
  the Card text and the Epic of the Card from its Facts too (`Conductor.Core.Facts.card_text_and_epic/1`,
  conductor#526), for the first prompt of that restart; all three are nil for a Wait of the to-do list.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          stop: pos_integer() | nil,
          change: :shown | :delayed | :ended | :not_acknowledged,
          comment: String.t() | nil,
          cause: String.t() | nil,
          ender: String.t() | nil,
          act: String.t() | nil,
          title: String.t() | nil,
          at: String.t() | nil,
          card_text: String.t() | nil,
          epic: String.t() | nil,
          feature: String.t() | nil
        }

  alias Conductor.Core.Facts

  @enforce_keys [:card, :stop, :change]
  defstruct [
    :card,
    :stop,
    :change,
    comment: nil,
    cause: nil,
    ender: nil,
    act: nil,
    title: nil,
    at: nil,
    card_text: nil,
    epic: nil,
    feature: nil
  ]

  @doc "`event` with the Card text and the Epic of its Card from `facts`, the Facts of the Card (conductor#526)."
  @spec with_card_text(t(), map()) :: t()
  def with_card_text(%__MODULE__{} = event, facts),
    do: struct!(event, Facts.card_text_and_epic(facts))
end
