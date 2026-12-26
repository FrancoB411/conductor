defmodule Conductor.Runtime.StateKeeper.StopWrites do
  @moduledoc """
  The helper of `StateKeeper.StopRecorder` that writes the Stops of each Card at a Clock Fact (conductor#53,
  conductor#83). Only the StopRecorder calls it, so the StateKeeper stays the one owner of the `stops` table
  (guides/architecture/boundary.md, rule 11).

  For each Card it reads the view through `StateKeeper.StopView`, asks `Conductor.Core.Stops` for the changes and the
  notices, and writes them through `StateKeeper.StopTable`: the end and the start of a Stop, and `delayed_at` once, when
  the open Stop passes its time budget. It gives one `StopChanged` Event for each notice, with the Cause of the Stop and
  who ends it (conductor#564), and the StateKeeper publishes them. A failed read or write gives no Event, and the next
  Clock Fact tries again.
  """

  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.PerformanceRecorder
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.StateKeeper.StopView

  @typedoc "An Event of the Stops of a Clock Fact."
  @type event :: StopChanged.t()

  @typedoc "The Card and the id of each open Stop that showed."
  @type shown :: MapSet.t({binary(), integer()})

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
  `engineers` (by Card) runs on, or that has an open Stop. It reads `times`, such as `waiting`, the Cards that the
  newest Build queue holds (conductor#359), and `today`, the today `MeasureInputs` Fact kept. From the Cards and that
  Fact `StateKeeper.PerformanceRecorder.merge_waits/2` gives the time since each Card in Review has its pull request
  green, and the merge budget (conductor#94, conductor#537). Gives the `StopChanged` Event of each notice.
  """
  @spec record(map(), map(), map(), DateTime.t()) :: [event()]
  def record(cards, engineers, times, now) do
    # A read that fails records nothing at this Clock Fact; StopTable logs it, and the next Clock Fact tries again.
    case known(cards, engineers, times) do
      {:ok, open, known} ->
        for card <- Enum.uniq(Map.keys(cards) ++ Map.keys(engineers) ++ Map.keys(open)),
            event <- record_card(card, open[card], StopView.of(card, known), now, cards[card]),
            do: event

      :error ->
        []
    end
  end

  # The open Stops and what the StateKeeper knows, with the green times and the merge budget (conductor#94,
  # conductor#537). It adds the newest commit of each Card whose walk stops at a required check with no status
  # (conductor#533), and the wait "No CI started after" (conductor#673).
  defp known(cards, engineers, times) do
    merge = PerformanceRecorder.merge_waits(cards, Map.get(times, :today))

    StopView.known(
      cards,
      engineers,
      times
      |> Map.delete(:today)
      |> Map.merge(merge)
      |> Map.put(:unreported, unreported_heads(cards))
      |> Map.put(:no_ci_started_after, no_ci_started_after())
    )
  end

  # The seconds after which a check that has no status names itself on the Card's Stop: the setting
  # `NO_CI_STARTED_AFTER` (config :conductor, :no_ci_started_after), 10 minutes when it is not set.
  defp no_ci_started_after, do: Application.get_env(:conductor, :no_ci_started_after) || 600

  # The head of each Card of `cards` whose walk stops at RequiredChecksReported (`Stops.unreported_head/1`,
  # conductor#122, conductor#531). The StopView times "No CI started after" for it from the push time (conductor#533).
  defp unreported_heads(cards),
    do:
      for(
        {card, entry} <- cards,
        head = Stops.unreported_head(entry),
        head != nil,
        into: %{},
        do: {card, head}
      )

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
                comment: if(notice == :delayed, do: Stops.alert(with_text(open, changes))),
                cause: open.cause,
                ender: Stops.ender(with_text(open, changes)),
                act: if(notice == :delayed, do: Stops.act(with_text(open, changes), view))
              },
              (entry || %{})[:facts] || %{}
            )
    else
      :error -> []
    end
  end

  # `open` with the new text that `changes` give it, so a Delay comment quotes the newest error (conductor#284), and
  # the alert and the ender read the text of the Stop as it is now (conductor#650).
  defp with_text(open, [{:text, text}]), do: %{open | text: text}
  defp with_text(open, _changes), do: open

  defp delay(open, notices, now),
    do: if(:delayed in notices, do: StopTable.delay(open, now), else: :ok)
end
