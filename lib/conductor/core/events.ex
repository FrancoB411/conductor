defmodule Conductor.Core.Events do
  @moduledoc """
  The Events of one update of a Card's Facts (guides/architecture/loop-and-state.md, section 5). The StateKeeper
  calls `of_update/5` after each Fact, and publishes each Event it gives on the EventBus:

  - the Events of a new walk (`Conductor.Core.Events.Walked`): one `CardChanged`, when the walk of the Card's
    Transitions changes, or when CI failed on a new commit (conductor#33); after it one `CheckRanAgain`, when the walk
    names a request to run its stopping Check again (conductor#204); and one `MovedBack`, when a Check that failed
    moves the Card back to an earlier Stage (conductor#59);
  - one `InputChanged` for each new change of an input that the Owner approved with the move into Build
    (`Conductor.Core.Approval`, conductor#84). Its key holds the time of the newest edit of the Card and the newest
    commit of its pull request, as the GitHost Sensor read them. So a change that is undone and done again gives a
    second comment;
  - one `InputArrived` for each new Input of a Card in Build: a change of its Card text, or a new Comment of the Owner
    or the TechLead (`Conductor.Core.Notices`, conductor#57);
  - one `WorkEnded` (`of_ending/4`) when the Card's work ends (`Conductor.Core.Work.over/2`: Done, off the Board, its
    issue closed; conductor#58, conductor#464); after it one `EpicMet`, when the Card steps into Done and its merge meets
    its open Epic (conductor#201).

  `of_dependencies/2` gives the Event of a new `Dependencies` Fact, the dependencies of the open Cards (conductor#73).

  `of_running/4` gives the `WorkEnded` Event of a Card whose work is over at each `Engineers` Fact that names its
  running Engineer (conductor#464). It is a level, not a change: an end that Conductor missed, while it was down or a
  Sensor failed, still stops the Engineer at the next Poller pass.

  `of_checks/3` gives the `ChecksRan` Event of a walk that ran Checks on a Card's pull request (conductor#54).

  `behind?/2` tells the StateKeeper, at its start, which saved Card waits on a move to the column of its Stage
  (conductor#171).
  """

  alias Conductor.Core.Events.ChecksRan
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Events.EpicMet
  alias Conductor.Core.Events.InputArrived
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Events.Walked
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts
  alias Conductor.Core.Work

  @doc """
  The Events of `card` when its Facts go from `saved` to `facts` and its walk from `before` to `walk`, in the order
  the StateKeeper publishes them.
  """
  @spec of_update(String.t(), Facts.t(), Facts.t(), map() | nil, map()) :: [
          Walked.event() | InputChanged.t() | InputArrived.t()
        ]
  def of_update(card, saved, facts, before, walk),
    do:
      Walked.of(card, saved, facts, before, walk) ++
        InputChanged.of(card, saved, facts) ++ InputArrived.of(card, saved, facts, walk)

  @doc """
  The Events of `card` when its Facts and walk go from `{saved, before}` to `{facts, walk}`, with `engineer?` true when
  its Engineer runs (conductor#58): one `WorkEnded` when the update ends the Card's work (`Conductor.Core.Work.over/2`),
  and after it one `EpicMet` when the Card steps into Done and its merge meets its open Epic (conductor#201).
  """
  @spec of_ending(String.t(), {Facts.t(), map() | nil}, {Facts.t(), map()}, boolean()) :: [
          WorkEnded.t() | EpicMet.t()
        ]
  def of_ending(card, {saved, before}, {facts, walk}, engineer?) do
    ending =
      case {Work.over(saved, before), Work.over(facts, walk)} do
        {nil, why} when why != nil -> [%WorkEnded{card: card, why: why, engineer?: engineer?}]
        _same -> []
      end

    ending ++ EpicMet.of(card, {saved, done(before)}, {facts, done(walk)})
  end

  @doc """
  The Event of `card`, with `facts` and `walk` (nil for a Card that the StateKeeper holds no Facts of), when a new
  `Engineers` Fact says whether its Engineer runs (`running?`, conductor#464): one `WorkEnded`, `found?: true`, when
  the Card's work is over and its Engineer runs. The StateKeeper reads it at each `Engineers` Fact, so a Card whose
  Engineer still runs after its work ended gets it at each Poller pass, until the Engineer stops; ObanUniqueJob runs
  its Stop Command once.
  """
  @spec of_running(String.t(), Facts.t() | nil, map() | nil, boolean()) :: [WorkEnded.t()]
  def of_running(card, facts, walk, true) do
    case Work.over(facts, walk) do
      nil -> []
      why -> [%WorkEnded{card: card, why: why, engineer?: true, found?: true}]
    end
  end

  def of_running(_card, _facts, _walk, false), do: []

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

  # `:done` when the walk gives Done, for the `EpicMet` Event: only the step into Done meets an Epic.
  defp done(%{stage: :done}), do: :done
  defp done(_walk), do: nil
end
