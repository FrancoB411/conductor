defmodule Conductor.Core.Events.EpicMet do
  @moduledoc """
  The Event the StateKeeper publishes when the merge of a Card of an open Epic meets the Epic (conductor#201;
  guides/architecture/card-lifecycle.md, "Epic done"): the Card steps into Done, and the Epic test on its merged commit
  holds the Scenarios of the Epic's newest Feature and carries no `:gap` tag (`Conductor.Core.Epic.met?/3`). It holds
  the Card, the Epic and the merged commit, the newest commit of the Card's pull request. The CommandPicker picks the
  close of the Epic from it (`Conductor.Core.CommandPicker.close/1`).

  `of/3` makes it.
  """

  alias Conductor.Core.Epic

  @type t :: %__MODULE__{card: String.t(), epic: String.t(), head: String.t()}

  @enforce_keys [:card, :epic, :head]
  defstruct [:card, :epic, :head]

  @doc """
  The Event of `card` when its work goes from `before` to `now`, each `{facts, why}` with `why` the reason its work
  ended (nil while it goes on): one `EpicMet` when the Card steps into Done and its merge meets its open Epic.
  """
  @spec of(String.t(), {map(), atom() | nil}, {map(), atom() | nil}) :: [t()]
  def of(
        card,
        {_saved, nil},
        {%{epic: %{open?: true} = epic, pull_request: %{merged: true, head: head}}, :done}
      ) do
    if Epic.met?(epic.scenarios, epic.test, head),
      do: [%__MODULE__{card: card, epic: epic.epic, head: head}],
      else: []
  end

  def of(_card, _before, _now), do: []
end
