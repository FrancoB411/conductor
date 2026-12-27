defmodule Conductor.Runtime.StateKeeper.EngineerQueue do
  @moduledoc """
  The helper of the StateKeeper that gives the Engineers their turns (conductor#203; guides/architecture/
  card-lifecycle.md, "Which Card is next for an Engineer"). At each pass of the Engineers Sensor (an `Engineers` Fact) and of
  the board reconcile (a `BuildOrder` Fact) it reads the saved Settings, so a Setting that the Owner saved holds at the
  next pass, with no restart. Then it:

  1. moves the Engineer limit by the change failure rate of the newest saved week (`Conductor.Core.EngineerLimit.follow/3`),
     once for each week, saves the new limit, and gives one `LimitChanged` Event for the move;
  2. gives the `BuildQueue` Event: the Cards in Build that wait for an Engineer, in the Board order of the newest
     `BuildOrder` Fact, with the Card text and the Epic of each from its Facts (conductor#526), the count of the
     Engineers that run, and the limit. From it the CommandPicker picks the start of
     the Engineer of each top waiting Card while fewer Engineers than the limit run (`CommandPicker.admit/1`).

  A Card waits when its Stage is Build, its work is not over (`Conductor.Core.Work.over/2`, such as a Card that someone
  closed in Build, conductor#741), no Engineer runs on it, and the session of its newest start ended: an
  `Engineers` Fact named that session, or the start ran before the first pass of this StateKeeper, as before a reboot.
  So a Card whose Engineer ended while its work goes on waits again, at its Board place (conductor#654). A start whose
  session no Fact named yet still starts: past the start budget its Card gets `engineer-not-started`. Each start names the session that it follows
  (`BuildQueue.ended/1`), so the Card gets one start for each end. A Card whose Engineer keeps dying soon after its
  start waits no more (`BuildQueue.waiting/3`): the Event names it in `dying`, and the TechLead decides. The Cards wait
  in the Board order of the newest `BuildOrder` Fact alone (conductor#525).

  An Engineer counts as running when the newest `Engineers` Fact names it, while a start or restart of its Card waits in
  ObanUniqueJob, and when such a job ran after that Fact: the next `Engineers` Fact has not seen it yet
  (`ObanUniqueJob.Remover.starts/0`). So the board reconcile, which comes between two `Engineers` Facts, starts no
  Engineer past the limit, and no second Engineer of a Card. A start that the newest `Engineers` Fact saw and that no
  longer runs ended. After a restart, no start is seen until the first `Engineers` Fact, so each kept start counts as
  running until then, and no Engineer starts past the limit.

  It also gives the merge queue of each repo (`merging`, conductor#548; `BuildQueue.merging/3`), from the kept
  `update_branch` of each Card (`ObanUniqueJob.Remover.kept/1`).

  A failed read of a table gives no Event, so no Engineer starts in that pass, and the next pass tries again.
  """

  # The specs name a Card as `binary()`, not `String.t()`, so the module stays within the limit of its dependencies.
  alias Conductor.Core.EngineerLimit
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Core.Work
  alias Conductor.Runtime.ObanUniqueJob.Remover
  alias Conductor.Runtime.StateKeeper.MeasureTable
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.StateKeeper.SettingTable

  @typedoc """
  What the StateKeeper keeps between passes: the Cards whose Engineer the newest `Engineers` Fact names, and the job ids
  of the kept starts and restarts that Fact saw (`:all` at the `Engineers` Fact itself).
  """
  @type seen :: %{running: [binary()], starts: MapSet.t(pos_integer()) | :all}

  @typedoc """
  The turns that the StateKeeper keeps: what the newest `Engineers` Fact saw, the newest Build queue, and the job ids of
  the starts and restarts whose session ran (`live`, conductor#654): an `Engineers` Fact named it, or it ran before the
  first pass of this StateKeeper. nil before that first pass.
  """
  @type turns :: %{
          seen: seen(),
          queue: BuildQueue.t() | nil,
          live: MapSet.t(pos_integer()) | nil
        }

  @doc "The turns of a new StateKeeper: no `Engineers` Fact saw anything yet, and no pass counted the queue."
  @spec new() :: turns()
  def new, do: %{seen: %{running: [], starts: MapSet.new()}, queue: nil, live: nil}

  @doc "What an `Engineers` Fact sees: each Card whose Engineer runs, and each kept start (`:all`)."
  @spec seen([%{card: binary()}]) :: seen()
  def seen(engineers), do: %{running: for(%{card: card} <- engineers, do: card), starts: :all}

  @doc """
  The Events of one pass, and the new `turns`: the `LimitChanged` of a move of the limit, if any, then the
  `BuildQueue`. `cards` are the StateKeeper's Cards, `order` the Board order of the Build column, `seen` what the
  newest `Engineers` Fact saw (`seen/1` at that Fact itself), and `now` the time of the last Clock Fact (nil before
  the first one). At an `Engineers` Fact the new turns keep each kept start as seen. A failed read gives no Event and
  keeps the turns.
  """
  @spec pass(%{binary() => map()}, [binary()], seen(), turns(), DateTime.t() | nil) ::
          {[BuildQueue.t() | LimitChanged.t()], turns()}
  def pass(cards, order, seen, turns, now) do
    with {:ok, saved} <- SettingTable.all(),
         {:ok, starts} <- Safely.run("read the starts of the Engineers", &Remover.starts/0),
         {:ok, updates} <- kept(:update_branch, "read the updates of the branches") do
      {limit, moves} = follow(EngineerLimit.settings(saved), saved["limit_moved_in"], now)
      {queue, live} = queue(cards, order, {seen, turns.live}, starts, limit)
      queue = with_merging(queue, cards, order, updates)

      {moves ++ [queue], %{turns | queue: queue, live: live, seen: seen_starts(seen, starts)}}
    else
      :error -> {[], turns}
    end
  end

  @doc """
  The room for a restart of the Engineer of `card` under the Engineer limit (conductor#672): the Engineer limit bounds
  every start. `seen` is what the newest `Engineers` Fact saw, and `waiting` the Cards of the newest Build queue. `:ok`
  when the Engineer of `card` runs, as a restart ends one session and starts one, or when fewer Engineers than the
  limit run. Else `{:full, limit, place}`, with the place of `card` in `waiting` (nil for a Card that does not wait in
  it): the Build queue starts its Engineer in its turn (conductor#654). It counts the running Engineers and reads the
  limit now, as `pass/5` does, so a start since the newest pass counts. A failed read gives `:error`, and no restart
  runs.
  """
  @spec room(seen(), [binary()], binary()) ::
          :ok | {:full, pos_integer(), pos_integer() | nil} | :error
  def room(seen, waiting, card) do
    with {:ok, saved} <- SettingTable.all(),
         {:ok, starts} <- Safely.run("read the starts of the Engineers", &Remover.starts/0) do
      running = running(seen, starts)
      limit = EngineerLimit.settings(saved)["max_running_cards"]

      if MapSet.member?(running, card) or MapSet.size(running) < limit,
        do: :ok,
        else: {:full, limit, place(waiting, card, 1)}
    end
  end

  # The place of `card` in `waiting`, from `at`, or nil.
  defp place([card | _rest], card, at), do: at
  defp place([_other | rest], card, at), do: place(rest, card, at + 1)
  defp place([], _card, _at), do: nil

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

  # At an `Engineers` Fact the new turns keep each kept start as seen.
  defp seen_starts(%{starts: :all} = seen, starts),
    do: %{seen | starts: ids(starts, [:waiting, :ran])}

  defp seen_starts(seen, _starts), do: seen

  # The job ids of the kept starts in one of `states`.
  defp ids(starts, states),
    do:
      for(
        {_card, jobs} <- starts,
        %{id: id, state: state} <- jobs,
        state in states,
        into: MapSet.new(),
        do: id
      )

  # The starts whose session ran (conductor#654). At the first pass of the StateKeeper: each start that ran, as before a
  # reboot. At an `Engineers` Fact: also the newest start that ran of each Card that it names running. Only the ids of
  # kept jobs stay.
  defp live(nil, _seen, starts), do: ids(starts, [:ran])

  defp live(live, %{starts: :all, running: running}, starts) do
    named = for card <- running, id <- [BuildQueue.ended(starts[card] || [])], id, do: id
    live |> MapSet.union(MapSet.new(named)) |> MapSet.intersection(ids(starts, [:waiting, :ran]))
  end

  defp live(live, _seen, _starts), do: live

  # The Build queue: the Cards in Build whose work goes on, with no running Engineer, as `BuildQueue.waiting/3` sorts
  # them. Gives the queue and the new `live`.
  defp queue(cards, order, {seen, live}, starts, limit) do
    live = live(live, seen, starts)
    running = running(seen, starts)

    free =
      for card <- order,
          %{facts: facts, walk: %{stage: :build} = walk} <- [cards[card]],
          not Work.over?(facts, walk),
          not MapSet.member?(running, card),
          do: card

    %{waiting: waiting, ends: ends, dying: dying} = BuildQueue.waiting(free, starts, live)

    {%BuildQueue{
       waiting: waiting,
       running: MapSet.size(running),
       limit: limit,
       ends: ends,
       dying: dying
     }, live}
  end

  # The Cards whose Engineer runs: the newest `Engineers` Fact names it, or a start or restart of it waits or ran since.
  defp running(seen, starts) do
    started =
      for {card, jobs} <- starts,
          job <- jobs,
          running?(job, seen.starts),
          into: MapSet.new(),
          do: card

    MapSet.union(MapSet.new(seen.running), started)
  end

  # A start that waits runs soon; a start that ran runs until the next `Engineers` Fact sees it.
  defp running?(%{state: :waiting}, _seen), do: true
  defp running?(%{state: :ran}, :all), do: false
  defp running?(%{state: :ran, id: id}, seen), do: not MapSet.member?(seen, id)
end
