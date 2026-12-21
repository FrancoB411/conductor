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
  alias Conductor.Core.Fingerprinter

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
        struct!(
          %CardChanged{
            card: card,
            stage: walk.stage,
            fix: walk.fix,
            fingerprint: walk.fingerprint,
            column: facts[:column],
            head: Facts.head(facts),
            failed_commits: failed,
            behind: behind(facts),
            listed: listed(facts),
            scenarios: scenarios(facts),
            owner_step: Facts.owner_step(facts)
          },
          Facts.card_text_and_epic(facts)
        )
      ],
      else: []
  end

  # The other inputs of a fix Command (conductor#574): the newest commit of master that the branch lacks, the listed
  # shortcut tags, and the hash of the Scenarios of the Epic's Feature and of the Epic test.
  defp behind(%{pull_request: %{behind: behind}}), do: behind
  defp behind(_facts), do: nil

  defp listed(%{shortcuts: %{listed: listed}}), do: listed
  defp listed(_facts), do: []

  defp scenarios(%{epic: %{scenarios: scenarios, test: %{scenarios: tested}}}),
    do: Fingerprinter.hash([scenarios, tested])

  defp scenarios(_facts), do: nil
end
