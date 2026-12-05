defmodule Conductor.Core.Events.InputChanged do
  @moduledoc """
  The Event the StateKeeper publishes when an input that the Owner approved with the move into Build changes: the
  Card's Story, its label, or a locked file that its pull request changes (`Conductor.Core.Approval`, conductor#84). It
  holds the key that names the change once, with the time of the Card's newest edit and the newest commit, and the text of the comment that
  tells the Owner.

  `of/3` makes it.
  """

  alias Conductor.Core.Approval

  @type t :: %__MODULE__{card: String.t(), key: String.t(), text: String.t()}

  @enforce_keys [:card, :key, :text]
  defstruct [:card, :key, :text]

  @doc """
  The Events of `card` when its Facts go from `saved` to `facts`: one for each new change of an approved input.
  Approval.changes/1 names each change with no time, so a later edit of the Card gives no second Event for a change
  that stays. The time goes into the key of each new change only.
  """
  @spec of(String.t(), map(), map()) :: [t()]
  def of(card, saved, facts) do
    for change <- Approval.changes(facts) -- Approval.changes(saved),
        do: %__MODULE__{card: card, key: change.key <> "@" <> at(facts), text: change.text}
  end

  # The time of the Card's newest edit and the newest commit of its pull request. A change has a `:card` Fact.
  defp at(%{card: card} = facts), do: "#{card.updated_at}/#{head(facts)}"

  defp head(%{pull_request: %{head: head}}), do: head
  defp head(_facts), do: nil
end
