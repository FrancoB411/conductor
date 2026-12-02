defmodule Conductor.Core.Events do
  @moduledoc """
  The Events of one update of a Card's Facts (guides/architecture/loop-and-state.md, section 5). The StateKeeper
  calls `of_update/5` after each Fact, and publishes each Event it gives on the EventBus:

  - one `CardChanged`, when the walk of the Card's Transitions changes, or when CI failed on a new commit (conductor#33);
  - one `InputChanged` for each new change of an input that the Owner approved with the move into Build
    (`Conductor.Core.Approval`, conductor#84).
  """

  alias Conductor.Core.Approval
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Facts

  @doc """
  The Events of `card` when its Facts go from `saved` to `facts` and its walk from `before` to `walk`, in the order
  the StateKeeper publishes them.
  """
  @spec of_update(String.t(), Facts.t(), Facts.t(), map() | nil, map()) :: [
          CardChanged.t() | InputChanged.t()
        ]
  def of_update(card, saved, facts, before, walk),
    do: card_changed(card, saved, facts, before, walk) ++ inputs_changed(card, saved, facts)

  defp card_changed(card, saved, facts, before, walk) do
    failed = Facts.failed_commits(facts)

    if walk != before or failed != Facts.failed_commits(saved),
      do: [
        struct!(
          CardChanged,
          Map.merge(walk, %{
            card: card,
            column: facts[:column],
            head: get_in(facts, [:pull_request, Access.key(:head)]),
            failed_commits: failed
          })
        )
      ],
      else: []
  end

  defp inputs_changed(card, saved, facts) do
    for change <- Approval.changes(facts) -- Approval.changes(saved),
        do: %InputChanged{card: card, key: change.key, text: change.text}
  end
end
