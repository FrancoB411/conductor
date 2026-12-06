defmodule Conductor.Runtime.StateKeeper.StopRecorder do
  @moduledoc """
  The helper of the StateKeeper that writes the Stops of each Card in the `stops` table (conductor#53;
  docs/decisions/0026-record-stops-before-checks.md), as the harness's WaitRecorder helps its StateKeeper. Only the
  StateKeeper calls it, so the StateKeeper stays the one owner of the table (guides/architecture/boundary.md, rule 11).

  At each Clock Fact it reads the view of each Card through its helper `StateKeeper.StopView`, asks `Conductor.Core.Stops` for the changes, and writes them
  through `StateKeeper.StopTable`, which logs a failed read or write and never crashes the StateKeeper. It writes the
  `stops` table, and the Score tables through `StateKeeper.ScoreRecorder`: no Fact and no Command.

  It also asks `Conductor.Core.Stops.notices/3` what the Owner must see of each open Stop (conductor#83). It writes
  `delayed_at` once, when the Stop passes its time budget, and returns one `StopChanged` Event for each notice; the
  StateKeeper publishes them. It names no EventBus, so it publishes nothing itself. It keeps the ids of the Stops that
  it showed, in memory only, so a shown Stop gives its Event once. After a restart the first Clock Fact gives the Event
  of each long open Stop again, and ObanUniqueJob drops the repeated Command. It keeps the time of the last Clock Fact
  too, so the to-do list of a Role (`Conductor.Core.ToDo`) reads the time from the Clock, not from the system.

  It owns the size of the table (guides/architecture/capacity.md): one open Stop for each Card at most (a unique index),
  and once a day it deletes the Stops that ended more than 56 days ago (`Conductor.Runtime.Storage.Stop` states the
  size). The time since a green pull request waits in Review stays in the StateKeeper's memory only: a restart starts
  its Time budget again. So does the time since a Card in Build waits on a required check with no status (conductor#122).

  It also keeps the failed reads in a row of each pull Sensor, from its `SensorRead` Facts, in memory only
  (`Conductor.Core.ToDo.put_read/2`, conductor#205), and puts each unreachable Sensor first on the Owner's list. After a
  restart each Sensor is reachable until two of its reads fail again.

  It keeps the Facts of no one Card that wait for the next Clock Fact. So it also keeps the newest `ReviewScores` Fact
  of each Card, and at each Clock Fact hands them to its helper `StateKeeper.ScoreRecorder`, which records their Score
  rows and runs the weekly pass of the TechLead's refactor list (conductor#210). The pass gives no Event.

  It hands each refusal by the AI Coding Tool's own guard to its helper `StateKeeper.RefusalRecorder` (conductor#222).
  At each Clock Fact, the newest refusal of a Card that no prompt answered goes into the view of the Card, so
  `Conductor.Core.Stops` gives the Wait `guard-refused`.
  """

  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.RefusalRecorder
  alias Conductor.Runtime.StateKeeper.ScoreRecorder
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.StateKeeper.StopView

  # The days that the table keeps a Stop after its end.
  @keep_days 56

  @typedoc """
  A Fact of no one Card that the helper takes: the `Engineers` of a Poller pass, the `Clock`'s time, or the last
  `DeployFailed` (conductor#213), or a `SensorRead` (conductor#205). The helper matches each by its one field, so it
  names no Fact module.
  """
  @type fact ::
          %{required(:engineers) => list()}
          | ScoreRecorder.fact()
          | %{required(:now) => term()}
          | %{required(:log_tail) => term()}
          | %{required(:sensor) => atom(), required(:result) => atom()}

  @typedoc """
  What the helper keeps between two Facts: the newest Engineers, the time since each Card in Review has its pull
  request green, the time since each Card in Build waits on a required check with no status on its newest commit
  (conductor#122), the day of the last delete, the Card and the id of each open Stop that showed on its Card, the time of the
  last Clock Fact, the last failed Deploy of Conductor, the Score rows that wait for the next Clock Fact, and the
  failed reads in a row of each pull Sensor.
  """
  @type t :: %{
          engineers: list(),
          green: map(),
          unreported: map(),
          cleaned_on: term(),
          shown: MapSet.t(),
          now: DateTime.t() | nil,
          deploy_failed: map() | nil,
          scores: ScoreRecorder.t(),
          sensors: StopView.sensor_reads()
        }

  @typedoc "One row of the `stops` table."
  @type stop :: StopTable.stop()

  @doc "What the helper keeps before its first Fact."
  @spec new() :: t()
  def new,
    do: %{
      engineers: [],
      green: %{},
      unreported: %{},
      cleaned_on: nil,
      shown: MapSet.new(),
      now: nil,
      deploy_failed: nil,
      scores: ScoreRecorder.new(),
      sensors: %{}
    }

  @doc "The Stops of `card`, the oldest start first, read through `StateKeeper.StopTable`; `:error` when the read fails."
  defdelegate of_card(card), to: StopTable

  @doc "The time of the last Clock Fact, in Unix seconds, for `StateKeeper.now/0` (conductor#126)."
  @spec now(t()) :: integer()
  def now(%{now: now}), do: DateTime.to_unix(now)

  @doc "Keeps the last failed Deploy of a `DeployFailed` Fact, for the TechLead's to-do list (conductor#213)."
  @spec keep_deploy_failed(t(), %{required(:log_tail) => term()}) :: t()
  def keep_deploy_failed(stops, fact), do: %{stops | deploy_failed: fact}

  @doc "Counts the end of one read of a pull Sensor, a `SensorRead` Fact (conductor#205)."
  @spec keep_sensor_read(t(), %{required(:sensor) => atom(), required(:result) => atom()}) :: t()
  def keep_sensor_read(stops, fact),
    do: %{stops | sensors: StopView.put_read(stops.sensors, fact)}

  @doc "Keeps the `ReviewScores` Fact `fact` of a Card, for the next Clock Fact (conductor#210)."
  @spec keep_scores(t(), ScoreRecorder.fact()) :: t()
  def keep_scores(stops, fact), do: %{stops | scores: ScoreRecorder.keep(stops.scores, fact)}

  @doc "The TechLead's newest weekly refactor list (`StateKeeper.ScoreRecorder.newest/0`)."
  defdelegate refactor_list(), to: ScoreRecorder, as: :newest

  @typedoc "A refusal by the AI Coding Tool's own guard (conductor#222)."
  @type refusal :: RefusalRecorder.refusal()

  @doc "Records `refusal` with the Facts of its Card (`StateKeeper.RefusalRecorder.record/2`)."
  defdelegate record_refusal(refusal, facts), to: RefusalRecorder, as: :record

  @doc "Keeps the Engineers of an `Engineers` Fact, for the next Clock Fact."
  @spec keep_engineers(t(), %{required(:engineers) => list()}) :: t()
  def keep_engineers(stops, %{engineers: engineers}), do: %{stops | engineers: engineers}

  @doc """
  At a `Clock` Fact, writes the changes to the Stops at its time of each Card that `cards` (the StateKeeper's Cards)
  holds, that an Engineer runs on, or that has an open Stop, then deletes the old Stops once a day. Then records the
  Score rows that wait, and runs the weekly pass (`StateKeeper.ScoreRecorder.update/3`). Gives the `StopChanged` Events
  of the Clock Fact, for the StateKeeper to publish.
  """
  @spec update(t(), %{required(:now) => DateTime.t()}, map()) :: {t(), [StopChanged.t()]}
  def update(stops, %{now: now}, cards) do
    green = green_since(cards, stops.green, now)
    unreported = unreported_since(cards, stops.unreported, now)
    times = %{green: green, unreported: unreported}
    events = record(cards, Map.new(stops.engineers, &{&1.card, &1}), times, now)
    {events, shown} = once(events, stops.shown)

    {%{
       stops
       | green: green,
         unreported: unreported,
         cleaned_on: clean(stops.cleaned_on, now),
         shown: shown,
         now: now,
         scores: ScoreRecorder.update(stops.scores, now, cards)
     }, events}
  end

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`, through `StateKeeper.StopView`): the unreachable Sensors
  (conductor#205) and the last failed Deploy (conductor#213) first, then the open Stops at the time of the last Clock
  Fact, none before the first one. `:error` when the read fails.
  """
  @spec to_do(t(), StopView.role()) :: {:ok, [StopView.item()]} | :error
  def to_do(stops, role), do: StopView.to_do(stops.now, stops.deploy_failed, stops.sensors, role)

  # A read that fails records nothing at this Clock Fact; StopTable logs it, and the next Clock Fact tries again.
  defp record(cards, engineers, times, now) do
    case StopView.known(cards, engineers, times) do
      {:ok, open, known} ->
        for card <- Enum.uniq(Map.keys(cards) ++ Map.keys(engineers) ++ Map.keys(open)),
            event <- record_card(card, open[card], StopView.of(card, known), now),
            do: event

      :error ->
        []
    end
  end

  # Writes the changes of one Card, and the Delay of its open Stop, and gives the Events of its notices. A failed write
  # gives no Event: the next Clock Fact tries again.
  defp record_card(card, open, view, now) do
    changes = Stops.changes(open, view, now)
    notices = Stops.notices(open, changes, now)

    with :ok <- StopTable.write(card, open, changes),
         :ok <- delay(open, notices, now) do
      for notice <- notices,
          do: %StopChanged{
            card: card,
            stop: open.id,
            change: notice,
            label: Stops.label(notice, open),
            comment: if(notice == :delayed, do: Stops.alert(with_text(open, changes)))
          }
    else
      :error -> []
    end
  end

  # `open` with the new text that `changes` give it, so a Delay comment quotes the newest error (conductor#284).
  defp with_text(open, [{:text, text}]), do: %{open | text: text}
  defp with_text(open, _changes), do: open

  defp delay(open, notices, now),
    do: if(:delayed in notices, do: StopTable.delay(open, now), else: :ok)

  # Keeps the first `:shown` Event of each Stop only, and forgets a Stop when it ends. A Stop is known by its Card and
  # its id: SQLite can give the id of a deleted row to a new one.
  defp once(events, shown) do
    events = Enum.reject(events, &(&1.change == :shown and {&1.card, &1.stop} in shown))

    Enum.reduce(events, {events, shown}, fn
      %{change: :shown} = event, {events, shown} ->
        {events, MapSet.put(shown, {event.card, event.stop})}

      %{change: :ended} = event, {events, shown} ->
        {events, MapSet.delete(shown, {event.card, event.stop})}

      _event, acc ->
        acc
    end)
  end

  # Deletes the Stops that ended more than 56 days before `now`, once a day: it returns the day of the last delete that
  # worked, so a failed delete runs again at the next Clock Fact.
  defp clean(cleaned_on, now) do
    today = DateTime.to_date(now)

    cond do
      cleaned_on == today -> today
      StopTable.delete_ended_before(DateTime.add(now, -@keep_days, :day)) == :ok -> today
      true -> cleaned_on
    end
  end

  # The time since each Card in Build waits on a required check with no status on its newest commit (conductor#122):
  # kept from the last Clock Fact for the same commit, else now. The key is the Card; the value its commit and time.
  # It lives in memory, as the time of a green pull request does: a restart starts "No CI started after" again.
  defp unreported_since(cards, unreported, now) do
    for {card, %{facts: facts, walk: %{stage: :build}}} <- cards,
        commit = StopView.unreported_commit(facts),
        commit != nil,
        into: %{} do
      case unreported[card] do
        {^commit, since} -> {card, {commit, since}}
        _new -> {card, {commit, now}}
      end
    end
  end

  # The time since each Card in Review has its pull request green: kept from the last Clock Fact, else now.
  # shortcut: [sc-7918e822] the time lives in memory, so a restart ends an open merge-not-run Stop by card-changed and
  # starts its Time budget again; the upgrade path is conductor#94
  defp green_since(cards, green, now) do
    for {card,
         %{facts: %{pull_request: %{ci: "success", merged: false}}, walk: %{stage: :review}}} <-
          cards,
        into: %{},
        do: {card, Map.get(green, card, now)}
  end
end
