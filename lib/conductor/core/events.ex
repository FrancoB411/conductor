defmodule Conductor.Core.Events do
  @moduledoc """
  The Events of one update of a Card's Facts (guides/architecture/loop-and-state.md, section 5). The StateKeeper
  calls `of_update/5` after each Fact, and publishes each Event it gives on the EventBus:

  - one `CardChanged`, when the walk of the Card's Transitions changes, or when CI failed on a new commit (conductor#33);
  - one `InputChanged` for each new change of an input that the Owner approved with the move into Build
    (`Conductor.Core.Approval`, conductor#84). Its key holds the time of the newest edit of the Card and the newest
    commit of its pull request, as the GitHost Sensor read them. So a change that is undone and done again gives a
    second comment.

  `of_dependencies/2` gives the Event of a new `Dependencies` Fact, the dependencies of the open Cards (conductor#73).
  """

  alias Conductor.Core.Approval
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.DependenciesChanged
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

  @doc """
  The Event of a new `Dependencies` Fact (conductor#73): one `DependenciesChanged` when it differs from the `saved` one
  (nil before the first), none when it is the same.
  """
  @spec of_dependencies(Facts.Dependencies.t() | nil, Facts.Dependencies.t()) :: [
          DependenciesChanged.t()
        ]
  def of_dependencies(same, same), do: []
  def of_dependencies(_saved, fact), do: [%DependenciesChanged{dependencies: fact}]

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

  # Approval.changes/1 names each change with no time, so a later edit of the Card gives no second Event for a change
  # that stays. The time goes into the key of each new change only.
  defp inputs_changed(card, saved, facts) do
    for change <- Approval.changes(facts) -- Approval.changes(saved),
        do: %InputChanged{card: card, key: change.key <> "@" <> at(facts), text: change.text}
  end

  # The time of the Card's newest edit and the newest commit of its pull request. A change has a `:card` Fact.
  defp at(%{card: card} = facts),
    do: "#{card.updated_at}/#{get_in(facts, [:pull_request, Access.key(:head)])}"
end
