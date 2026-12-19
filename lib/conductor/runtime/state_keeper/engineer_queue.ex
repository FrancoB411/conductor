defmodule Conductor.Runtime.StateKeeper.EngineerQueue do
  @moduledoc """
  The helper of the StateKeeper that gives the Engineers their turns (conductor#203; guides/architecture/
  card-lifecycle.md, "Which Card gets an Engineer"). At each pass of the Engineers Sensor (an `Engineers` Fact) and of
  the board reconcile (a `BuildOrder` Fact) it reads the saved Settings, so a Setting that the Owner saved holds at the
  next pass, with no restart. Then it:

  1. moves the Engineer limit by the change failure rate of the newest saved week (`Conductor.Core.EngineerLimit.follow/3`),
     once for each week, saves the new limit, and gives one `LimitChanged` Event for the move;
  2. gives the `BuildQueue` Event: the Cards in Build that wait for an Engineer, in the Board order of the newest
     `BuildOrder` Fact, with the Card text and the Epic of each from its Facts (conductor#526), the count of the
     Engineers that run, and the limit. From it the CommandPicker picks the start of
     the Engineer of each top waiting Card while fewer Engineers than the limit run (`CommandPicker.admit/1`).

  A Card waits when its Stage is Build, no Engineer runs on it, and ObanUniqueJob keeps no start of its Engineer
  (`ObanUniqueJob.Remover.kept/1`). So a Card whose Engineer ended while its work goes on does not wait: its Engineer
  started once, as before this Card (`StartEngineer`). The Cards wait in the Board order of the newest `BuildOrder` Fact
  alone (conductor#525).

  An Engineer counts as running when the newest `Engineers` Fact names it, while the start of its Card waits in
  ObanUniqueJob, and when its start ran after that Fact: the next `Engineers` Fact has not seen it yet. So the board
  reconcile, which comes between two `Engineers` Facts, starts no Engineer past the limit. A start that the newest
  `Engineers` Fact saw and that no longer runs ended. After a restart, no start is seen until the first `Engineers`
  Fact, so each kept start counts as running until then, and no Engineer starts past the limit.

  The same Event names each Card in Build whose start the newest `Engineers` Fact did not see yet (`starting`,
  conductor#472): its Engineer starts, so the Card has no Stop.

  It also gives the merge queue of each repo (`merging`, conductor#548; `BuildQueue.merging/3`), from the kept
  `update_branch` of each Card (`ObanUniqueJob.Remover.kept/1`).

  A failed read of a table gives no Event, so no Engineer starts in that pass, and the next pass tries again.
  """

  alias Conductor.Core.EngineerLimit
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Runtime.ObanUniqueJob.Remover
  alias Conductor.Runtime.StateKeeper.MeasureTable
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.StateKeeper.SettingTable

  @typedoc """
  What the StateKeeper keeps between passes: the Cards whose Engineer the newest `Engineers` Fact names, and the Cards
  whose kept start that Fact saw (`:all` at the `Engineers` Fact itself).
  """
  @type seen :: %{running: [String.t()], starts: MapSet.t(String.t()) | :all}

  @typedoc "The turns that the StateKeeper keeps: what the newest `Engineers` Fact saw, and the newest Build queue."
  @type turns :: %{seen: seen(), queue: BuildQueue.t() | nil}

  @doc "The turns of a new StateKeeper: no `Engineers` Fact saw anything yet, and no pass counted the queue."
  @spec new() :: turns()
  def new, do: %{seen: %{running: [], starts: MapSet.new()}, queue: nil}

  @doc "What an `Engineers` Fact sees: each Card whose Engineer runs, and each kept start (`:all`)."
  @spec seen([%{card: String.t()}]) :: seen()
  def seen(engineers), do: %{running: for(%{card: card} <- engineers, do: card), starts: :all}

  @doc """
  The Events of one pass, and the new `turns`: the `LimitChanged` of a move of the limit, if any, then the
  `BuildQueue`. `cards` are the StateKeeper's Cards, `order` the Board order of the Build column, `seen` what the
  newest `Engineers` Fact saw (`seen/1` at that Fact itself), and `now` the time of the last Clock Fact (nil before
  the first one). At an `Engineers` Fact the new turns keep each kept start as seen. A failed read gives no Event and
  keeps the turns.
  """
  @spec pass(%{String.t() => map()}, [String.t()], seen(), turns(), DateTime.t() | nil) ::
          {[BuildQueue.t() | LimitChanged.t()], turns()}
  def pass(cards, order, seen, turns, now) do
    with {:ok, saved} <- SettingTable.all(),
         {:ok, starts} <- kept(:start_engineer, "read the starts of the Engineers"),
         {:ok, updates} <- kept(:update_branch, "read the updates of the branches") do
      {limit, moves} = follow(EngineerLimit.settings(saved), saved["limit_moved_in"], now)
      queue = with_merging(queue(cards, order, seen, starts, limit), cards, order, updates)
      kept = MapSet.new(for {card, _state} <- starts, do: card)

      {moves ++ [queue],
       %{queue: queue, seen: if(seen.starts == :all, do: %{seen | starts: kept}, else: seen)}}
    else
      :error -> {[], turns}
    end
  end

  # `queue` with the merge queue of each repo (conductor#548), and the Card text and the Epic of each waiting Card
  # (conductor#526).
  defp with_merging(queue, cards, order, updates),
    do: %{
      queue
      | merging: BuildQueue.merging(cards, order, updates),
        card_texts: BuildQueue.card_texts(cards, queue.waiting)
    }

  # The kept jobs of the Command `name` by Card, or `:error` when the read fails.
  defp kept(name, what), do: Safely.run(what, fn -> Remover.kept(name) end)

  # The limit after the change failure rate of the newest week, and the Event of its move.
  defp follow(settings, moved_in, now) do
    limit = settings["max_running_cards"]

    with {:ok, rate} <- MeasureTable.failure_rate(),
         {:move, to, text} <- EngineerLimit.follow(settings, moved_in, rate),
         :ok <-
           SettingTable.save(
             %{
               "max_running_cards" => to,
               "limit_moved_in" => rate.period,
               "limit_change" => text
             },
             now
           ) do
      {to, [%LimitChanged{from: limit, to: to, period: rate.period, text: text}]}
    else
      _stay -> {limit, []}
    end
  end

  defp queue(cards, order, seen, starts, limit) do
    started = for {card, state} <- starts, running?(state, card, seen.starts), do: card
    running = MapSet.union(MapSet.new(seen.running), MapSet.new(started))

    waiting =
      for card <- order,
          match?(%{walk: %{stage: :build}}, cards[card]),
          not MapSet.member?(running, card),
          not is_map_key(starts, card),
          do: card

    %BuildQueue{
      waiting: waiting,
      running: MapSet.size(running),
      limit: limit,
      starting: starting(cards, started, seen)
    }
  end

  # A Card in Build whose start no `Engineers` Fact names yet starts its Engineer: it has no Stop (conductor#472).
  defp starting(cards, started, seen),
    do:
      for(
        card <- started,
        match?(%{walk: %{stage: :build}}, cards[card]),
        card not in seen.running,
        do: card
      )

  # A start that waits runs soon; a start that ran runs until the next `Engineers` Fact sees it.
  defp running?(:waiting, _card, _seen), do: true
  defp running?(:ran, _card, :all), do: false
  defp running?(:ran, card, seen), do: not MapSet.member?(seen, card)
end
