defmodule Conductor.Core.Events do
  @moduledoc """
  The Events of one update of a Card's Facts (guides/architecture/loop-and-state.md, section 5). The StateKeeper
  calls `of_update/5` after each Fact, and publishes each Event it gives on the EventBus:

  - one `CardChanged`, when the walk of the Card's Transitions changes, or when CI failed on a new commit (conductor#33);
    after it one `CheckRanAgain`, when the walk names a request to run its stopping Check again (conductor#204);
  - one `InputChanged` for each new change of an input that the Owner approved with the move into Build
    (`Conductor.Core.Approval`, conductor#84). Its key holds the time of the newest edit of the Card and the newest
    commit of its pull request, as the GitHost Sensor read them. So a change that is undone and done again gives a
    second comment;
  - one `InputArrived` for each new Input of a Card in Build: a change of its Card text, or a new Comment of the Owner
    or the TechLead (`Conductor.Core.Notices`, conductor#57);
  - one `WorkEnded` (`of_ending/4`) when the Card's work ends: it got to Done, or the Owner took it off the Board
    (conductor#58); after it one `EpicMet`, when the Card's merge meets its open Epic (conductor#201).

  `of_dependencies/2` gives the Event of a new `Dependencies` Fact, the dependencies of the open Cards (conductor#73).

  `of_engineer/5` gives the `WorkEnded` Event of a Card whose work ended when a new `Engineers` Fact first names its
  running Engineer (conductor#58).

  `ended?/2` tells whether the work of a Card ended (conductor#202).

  `of_checks/3` gives the `ChecksRan` Event of a walk that ran Checks on a Card's pull request (conductor#54).

  `behind?/2` tells the StateKeeper, at its start, which saved Card waits on a move to the column of its Stage
  (conductor#171).
  """

  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.CheckRanAgain
  alias Conductor.Core.Events.ChecksRan
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Events.EpicMet
  alias Conductor.Core.Events.InputArrived
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts

  @doc """
  The Events of `card` when its Facts go from `saved` to `facts` and its walk from `before` to `walk`, in the order
  the StateKeeper publishes them.
  """
  @spec of_update(String.t(), Facts.t(), Facts.t(), map() | nil, map()) :: [
          CardChanged.t() | CheckRanAgain.t() | InputChanged.t() | InputArrived.t()
        ]
  def of_update(card, saved, facts, before, walk),
    do:
      ran_again(card_changed(card, saved, facts, before, walk), walk) ++
        InputChanged.of(card, saved, facts) ++ InputArrived.of(card, saved, facts, walk)

  # The newest commit of the Card's pull request, or nil before the Card has one.
  defp head(%{pull_request: %{head: head}}), do: head
  defp head(_facts), do: nil

  # A `CardChanged` whose walk names a request to run its stopping Check again is followed by its `CheckRanAgain`
  # (conductor#204).
  defp ran_again(changed, walk), do: changed ++ CheckRanAgain.of(changed, walk)

  @doc """
  The Events of `card` when its Facts and walk go from `{saved, before}` to `{facts, walk}`, with `engineer?` true when
  its Engineer runs (conductor#58): one `WorkEnded` when the update ends the Card's work, and after it one `EpicMet`
  when the Card steps into Done and its merge meets its open Epic (conductor#201).
  """
  @spec of_ending(String.t(), {Facts.t(), map() | nil}, {Facts.t(), map()}, boolean()) :: [
          WorkEnded.t() | EpicMet.t()
        ]
  def of_ending(card, {saved, before}, {facts, walk}, engineer?) do
    {was, now} = {ended(saved, before), ended(facts, walk)}

    of_work(card, {was, engineer?}, {now, engineer?}) ++
      EpicMet.of(card, {saved, was}, {facts, now})
  end

  @doc """
  The Event of `card`, with `facts` and `walk`, when a new `Engineers` Fact says that its Engineer runs (`now`) where
  the last said `was` (conductor#58): one `WorkEnded` when the Card's work ended and its Engineer runs where none ran.
  """
  @spec of_engineer(String.t(), Facts.t(), map() | nil, boolean(), boolean()) :: [WorkEnded.t()]
  def of_engineer(card, facts, walk, was, now),
    do: of_work(card, {ended(facts, walk), was}, {ended(facts, walk), now})

  @doc """
  True when the work of a Card with `facts` and `walk` ended: its walk gives Done, or the Board Sensor read no column
  for it. The StateKeeper reads it for the `EngineerEnded` Event of a Card whose work goes on (conductor#202).
  """
  @spec ended?(Facts.t(), map() | nil) :: boolean()
  def ended?(facts, walk), do: ended(facts, walk) != nil

  @doc """
  The Event of `card` when its Facts and saved Check results go from `before` to `now`, each `{facts, results}`
  (conductor#54): one `ChecksRan` when the walk ran Checks on the newest commit of the Card's pull request, and the
  commit or the results changed (`Conductor.Core.Events.ChecksRan.of/3`).
  """
  @spec of_checks(String.t(), {Facts.t(), map()}, {Facts.t(), map()}) :: [ChecksRan.t()]
  defdelegate of_checks(card, before, now), to: ChecksRan, as: :of

  @doc """
  True when the saved `facts` and `walk` of a Card put its Stage later than its column, so the CommandPicker moves it:
  such as a merge that an older release read, and kept in Build (conductor#171). False for a column of no Stage, or
  none. The order is the one of the CommandPicker's move (`Conductor.Core.CommandPicker`, `@columns`).
  """
  @spec behind?(Facts.t(), map()) :: boolean()
  def behind?(facts, %{stage: stage}) do
    case {stage_rank(stage), column_rank(facts[:column])} do
      {stage_rank, column_rank} when is_integer(column_rank) -> stage_rank > column_rank
      _no_column -> false
    end
  end

  # The place of each Stage, and of the column of each Stage, in the order of the Stages.
  for {{stage, column}, rank} <- [
        {{:draft, "Draft"}, 0},
        {{:build, "Build"}, 1},
        {{:review, "Review"}, 2},
        {{:done, "Done"}, 3}
      ] do
    defp stage_rank(unquote(stage)), do: unquote(rank)
    defp column_rank(unquote(column)), do: unquote(rank)
  end

  defp column_rank(_column), do: nil

  @doc """
  The Event of a new `Dependencies` Fact (conductor#73): one `DependenciesChanged` when it differs from the `saved` one
  (nil before the first), none when it is the same. The spec names the Fact by its field `cards`, which no other Fact
  has, so the module stays within the limit of its dependencies.
  """
  @spec of_dependencies(%{cards: map()} | nil, %{cards: map()}) :: [
          DependenciesChanged.t()
        ]
  def of_dependencies(same, same), do: []
  def of_dependencies(_saved, fact), do: [%DependenciesChanged{dependencies: fact}]

  # Why the work of a Card ended, or nil while it goes on; and whether the Card's Engineer runs.
  @typep work :: {:done | :off_board | nil, boolean()}

  # Why the work of a Card with `facts` and `walk` ended: `:done` when the walk gives Done, `:off_board` when the Board
  # Sensor read no column for it, and nil while the work goes on.
  @spec ended(Facts.t(), map() | nil) :: :done | :off_board | nil
  defp ended(_facts, %{stage: :done}), do: :done
  defp ended(%{column: nil}, _walk), do: :off_board
  defp ended(_facts, _walk), do: nil

  # The Event of `card` when its work goes from `before` to `now`: one `WorkEnded` when the work ends, and one when an
  # Engineer of a Card whose work ended runs where none ran. None while the work goes on, and none with no change.
  @spec of_work(String.t(), work(), work()) :: [WorkEnded.t()]
  defp of_work(_card, _before, {nil, _engineer?}), do: []

  defp of_work(card, {nil, _was}, {why, engineer?}),
    do: [%WorkEnded{card: card, why: why, engineer?: engineer?}]

  defp of_work(card, {_why, false}, {why, true}),
    do: [%WorkEnded{card: card, why: why, engineer?: true}]

  defp of_work(_card, _before, _now), do: []

  defp card_changed(card, saved, facts, before, walk) do
    failed = Facts.failed_commits(facts)

    if walk != before or failed != Facts.failed_commits(saved),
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
end
