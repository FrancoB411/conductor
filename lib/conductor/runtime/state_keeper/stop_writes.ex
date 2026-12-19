defmodule Conductor.Runtime.StateKeeper.StopWrites do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that writes the Stops of each Card at a Clock Fact (conductor#53,
  conductor#83). Only the StopRecorder calls it, so the StateKeeper stays the one owner of the `stops` table
  (guides/architecture/boundary.md, rule 11).

  For each Card it reads the view through `StateKeeper.StopView`, asks `Conductor.Core.Stops` for the changes and the
  notices, and writes them through `StateKeeper.StopTable`: the end and the start of a Stop, and `delayed_at` once, when
  the open Stop passes its time budget. It gives one `StopChanged` Event for each notice, with the Cause of the Stop and
  who ends it (conductor#564), and the StateKeeper publishes them. It also times each Card whose walk waits on a
  required check with no status (`unreported_since/3`), for "No CI started after". A failed read or write gives no Event, and the next Clock Fact tries again.
  """

  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.PerformanceRecorder
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.StateKeeper.StopView

  @typedoc "An Event of the Stops of a Clock Fact."
  @type event :: StopChanged.t()

  @typedoc "The Card and the id of each open Stop that showed."
  @type shown :: MapSet.t({String.t(), integer()})

  @doc """
  The time since each Card of `cards`, the StateKeeper's Cards, whose walk stops at a required check with no status on
  its newest commit (`Conductor.Core.Stops.unreported_head/1`, conductor#122, conductor#531): kept from `unreported`, the
  times of the last Clock Fact, for the same commit, else `now`. The key is the Card; the value its commit and time. It
  lives in memory: a restart starts "No CI started after" again.
  """
  @spec unreported_since(map(), %{binary() => {binary(), DateTime.t()}}, DateTime.t()) ::
          %{binary() => {binary(), DateTime.t()}}
  def unreported_since(cards, unreported, now) do
    for {card, entry} <- cards,
        commit = Stops.unreported_head(entry),
        commit != nil,
        into: %{} do
      case unreported[card] do
        {^commit, since} -> {card, {commit, since}}
        _new -> {card, {commit, now}}
      end
    end
  end

  @doc "No Stop shown yet."
  @spec none_shown() :: shown()
  def none_shown, do: MapSet.new()

  @doc """
  Keeps the first `:shown` Event of each Stop of `events` only, and forgets a Stop when it ends: a shown Stop gives its
  Event once. Gives the Events to publish and the Stops shown after them. A Stop is known by its Card and its id:
  SQLite can give the id of a deleted row to a new one.
  """
  @spec once([event()], shown()) :: {[event()], shown()}
  def once(events, shown) do
    events = for event <- events, not shown_before?(event, shown), do: event

    for event <- events, reduce: {events, shown} do
      {events, shown} -> {events, mark_shown(event, shown)}
    end
  end

  defp shown_before?(%{change: :shown} = event, shown), do: {event.card, event.stop} in shown
  defp shown_before?(_event, _shown), do: false

  defp mark_shown(%{change: :shown} = event, shown),
    do: MapSet.put(shown, {event.card, event.stop})

  defp mark_shown(%{change: :ended} = event, shown),
    do: MapSet.delete(shown, {event.card, event.stop})

  defp mark_shown(_event, shown), do: shown

  @doc """
  Writes the changes to the Stops at `now` of each Card that `cards` (the StateKeeper's Cards) holds, that one of
  `engineers` (by Card) runs on, or that has an open Stop, with `times`: `unreported`, the time since each Card in Build
  waits on a required check with no status (conductor#122), and `waiting`, the Cards that the newest Build queue holds
  (conductor#359). First it writes the merge history of the Cards
  (`StateKeeper.PerformanceRecorder.merge_times/2`, conductor#94), which gives the time since each Card in Review has
  its pull request green, and the merge budget. Gives the `StopChanged` Event of each notice.
  """
  @spec record(map(), map(), map(), DateTime.t()) :: [event()]
  def record(cards, engineers, times, now) do
    # A read that fails records nothing at this Clock Fact; StopTable logs it, and the next Clock Fact tries again.
    case known(cards, engineers, times, now) do
      {:ok, open, known} ->
        for card <- Enum.uniq(Map.keys(cards) ++ Map.keys(engineers) ++ Map.keys(open)),
            event <- record_card(card, open[card], StopView.of(card, known), now, cards[card]),
            do: event

      :error ->
        []
    end
  end

  # The open Stops and what the StateKeeper knows at `now`, after the merge history of the Cards (conductor#94).
  defp known(cards, engineers, times, now) do
    with {:ok, merge} <- PerformanceRecorder.merge_times(cards, now),
         do: StopView.known(cards, engineers, Map.merge(times, merge))
  end

  # Writes the changes of one Card, and the Delay of its open Stop, and gives the Events of its notices. A failed write
  # gives no Event: the next Clock Fact tries again. `entry` is the StateKeeper's entry of the Card, or nil: its Facts
  # give each Event the Card text and the Epic, for the restart of an Engineer that lost its login (conductor#526).
  defp record_card(card, open, view, now, entry) do
    changes = Stops.changes(open, view, now)
    notices = Stops.notices(open, changes, now)

    with :ok <- StopTable.write(card, open, changes),
         :ok <- delay(open, notices, now) do
      for notice <- notices,
          do:
            StopChanged.with_card_text(
              %StopChanged{
                card: card,
                stop: open.id,
                change: notice,
                comment: if(notice == :delayed, do: Stops.alert(for_alert(open, changes, view))),
                cause: open.cause,
                ender: Stops.ender(with_text(open, changes))
              },
              (entry || %{})[:facts] || %{}
            )
    else
      :error -> []
    end
  end

  # `open` with the new text that `changes` give it, so a Delay comment quotes the newest error (conductor#284), and
  # with the Stage of its Card, so the comment names who must act (conductor#275).
  defp for_alert(open, changes, view),
    do: open |> with_text(changes) |> Map.put(:stage, view.stage)

  defp with_text(open, [{:text, text}]), do: %{open | text: text}
  defp with_text(open, _changes), do: open

  defp delay(open, notices, now),
    do: if(:delayed in notices, do: StopTable.delay(open, now), else: :ok)
end
