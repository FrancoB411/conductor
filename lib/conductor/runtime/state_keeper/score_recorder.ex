defmodule Conductor.Runtime.StateKeeper.ScoreRecorder do
  @moduledoc """
  The helper of the StateKeeper that records the Score rows of the code reviews and runs the weekly pass of the
  TechLead's refactor list (conductor#210; `Conductor.Core.RefactorList`), as `StateKeeper.StopRecorder` records the
  Stops. Only `StateKeeper.StopRecorder` calls it, which keeps each Fact of the StateKeeper that waits for a `Clock`
  Fact.

  It keeps the newest `ReviewScores` Fact of each Card, in memory only, until the next `Clock` Fact. At that Fact it
  records the Score rows at its time, each with the files of its Card's pull request, through
  `StateKeeper.RefactorTable`, which records a row once. Then it runs the weekly pass: at the first `Clock` Fact of a
  week, the table saves the list of the week before, once. The pass gives no Event, so no Command runs for it. When a
  write fails, the rows wait for the next `Clock` Fact.

  It also records the counts of the refusals of Conductor's rules through `StateKeeper.RefusalTable` (conductor#761).
  They wait in memory for the next `Clock` Fact too.
  """

  alias Conductor.Runtime.StateKeeper.RefactorTable
  alias Conductor.Runtime.StateKeeper.RefusalTable

  @typedoc "The newest `ReviewScores` Fact of each Card whose rows wait for the next `Clock` Fact."
  @type t :: %{String.t() => %{card: String.t(), scores: [map()]}}

  @typedoc "The `ReviewScores` Fact. The helper matches it by its field `scores`, so it names no Fact module."
  @type fact :: %{required(:card) => String.t(), required(:scores) => [map()]}

  @doc "What the helper keeps before its first Fact."
  @spec new() :: t()
  def new, do: %{}

  @doc "Keeps the `ReviewScores` Fact `fact` until the next `Clock` Fact."
  @spec keep(t(), fact()) :: t()
  def keep(waiting, %{card: card} = fact), do: Map.put(waiting, card, fact)

  @doc """
  At the `Clock` Fact of the time `now`, records the rows that wait, with the files of each Card's pull request in
  `cards` (the StateKeeper's Cards), then runs the weekly pass. Gives the rows that still wait: none, or all of them
  when a write failed.
  """
  @spec update(t(), DateTime.t(), map()) :: t()
  def update(waiting, now, cards) do
    rows =
      for {card, %{scores: scores}} <- waiting,
          files = files(cards, card),
          score <- scores,
          do: Map.merge(score, %{card: card, files: files})

    with :ok <- RefactorTable.record(rows, now),
         :ok <- RefactorTable.weekly(now),
         do: new(),
         else: (:error -> waiting)
  end

  defp files(cards, card) do
    case get_in(cards, [card, :facts, :pull_request]) do
      %{files: files} when is_list(files) -> files
      _none -> []
    end
  end

  @doc "The newest refactor list (`StateKeeper.RefactorTable.newest/0`)."
  defdelegate newest(), to: RefactorTable

  @typedoc "The counts of the refusals that wait for the next `Clock` Fact (conductor#761)."
  @type refusals :: RefusalTable.pending()

  @doc "Adds one refusal of each rule to the counts that wait (`StateKeeper.RefusalTable.count/4`)."
  defdelegate count_refusals(pending, hook, rules, role), to: RefusalTable, as: :count

  @doc "Saves the counts that wait, and gives those that still wait (`StateKeeper.RefusalTable.save/2`)."
  defdelegate save_refusals(pending, now), to: RefusalTable, as: :save

  @doc "The saved counts of the last `days` days at `now` (`StateKeeper.RefusalTable.last/2`)."
  defdelegate refusals(now, days), to: RefusalTable, as: :last

  @doc "Deletes the counts of each day before the day of `oldest` (`StateKeeper.RefusalTable.delete_before/1`)."
  defdelegate delete_refusals(oldest), to: RefusalTable, as: :delete_before
end
