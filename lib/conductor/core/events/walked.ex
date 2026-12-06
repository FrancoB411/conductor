defmodule Conductor.Core.Events.Walked do
  @moduledoc """
  The Events of a new walk of a Card's Transitions (guides/architecture/loop-and-state.md, section 5), in the order the
  StateKeeper publishes them; `Conductor.Core.Events.of_update/5` gives them first:

  - one `CardChanged`, when the walk gives a new result, or when CI failed on a new commit (conductor#33). A new Check
    that stops the walk at the same Stage, with the same fix and fingerprint, picks no new Command, so it gives none;
  - after it one `CheckRanAgain`, when the walk names a request to run its stopping Check again (conductor#204);
  - one `MovedBack`, when a Check that failed moves the Card back to an earlier Stage (conductor#59).
  """

  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.CheckRanAgain
  alias Conductor.Core.Events.MovedBack
  alias Conductor.Core.Facts

  @typedoc "An Event of a new walk."
  @type event :: CardChanged.t() | CheckRanAgain.t() | MovedBack.t()

  @doc "The Events of `card` when its Facts go from `saved` to `facts` and its walk from `before` to `walk`."
  @spec of(String.t(), Facts.t(), Facts.t(), map() | nil, map()) :: [event()]
  def of(card, saved, facts, before, walk) do
    changed = card_changed(card, saved, facts, before, walk)
    changed ++ CheckRanAgain.of(changed, walk) ++ MovedBack.of(card, facts, before, walk)
  end

  # True when the walk gives a new result, whatever Check stops it.
  defp moved?(nil, _walk), do: true
  defp moved?(before, walk), do: Map.delete(before, :check) != Map.delete(walk, :check)

  defp card_changed(card, saved, facts, before, walk) do
    failed = Facts.failed_commits(facts)

    if moved?(before, walk) or failed != Facts.failed_commits(saved),
      do: [
        %CardChanged{
          card: card,
          stage: walk.stage,
          fix: walk.fix,
          fingerprint: walk.fingerprint,
          column: facts[:column],
          head: head(facts),
          failed_commits: failed
        }
      ],
      else: []
  end

  # The newest commit of the Card's pull request, or nil before the Card has one.
  defp head(%{pull_request: %{head: head}}), do: head
  defp head(_facts), do: nil
end
