defmodule Conductor.Core.Events.InputChanged do
  @moduledoc """
  The Event the StateKeeper publishes when an input that the Owner approved with the move into Build changes: the
  Card's Story, its label, or a locked file that its pull request changes (`Conductor.Core.Approval`, conductor#84). The
  approval of the move is such an Event too (conductor#543). It holds the key that names the change once, and the text
  of the comment that tells the Owner.

  `of/3` makes it.
  """

  alias Conductor.Core.Approval

  @type t :: %__MODULE__{card: String.t(), key: String.t(), text: String.t()}

  @enforce_keys [:card, :key, :text]
  defstruct [:card, :key, :text]

  @doc """
  The Events of `card` with `facts`: one for each change of an approved input whose key no change marker on the Card
  holds since its approval (conductor#543). So a reported change is never reported again, after a restart too. The
  Events depend on `facts` alone, not on the `saved` Facts before the update: an empty start and a warm start give the
  same Events. Until Conductor reads its comment back, the same change gives the same Event at each update, and
  ObanUniqueJob writes its comment once, by its fingerprint.
  """
  @spec of(String.t(), map(), map()) :: [t()]
  def of(card, _saved, facts) do
    reported = reported(facts)

    for change <- Approval.changes(facts),
        change.key not in reported,
        do: %__MODULE__{card: card, key: change.key, text: change.text}
  end

  defp reported(%{approval_marker: %{reported: reported}}), do: reported
  defp reported(_facts), do: []
end
