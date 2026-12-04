defmodule Conductor.Runtime.StateKeeper.StopRecorder do
  @moduledoc """
  The helper of the StateKeeper that writes the Stops of each Card in the `stops` table (conductor#53;
  docs/decisions/0026-record-stops-before-checks.md), as the harness's WaitRecorder helps its StateKeeper. Only the
  StateKeeper calls it, so the StateKeeper stays the one owner of the table (guides/architecture/boundary.md, rule 11).

  At each Clock Fact it builds the view of each Card, asks `Conductor.Core.Stops` for the changes, and writes them
  through `StateKeeper.StopTable`, which logs a failed read or write and never crashes the StateKeeper. It writes only
  the `stops` table: no Fact, no Event, no Command.

  It owns the size of the table (guides/architecture/capacity.md): one open Stop for each Card at most (a unique index),
  and once a day it deletes the Stops that ended more than 56 days ago (`Conductor.Runtime.Storage.Stop` states the
  size). The time since a green pull request waits in Review stays in the StateKeeper's memory only: a restart starts
  its Time budget again.
  """

  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.StopTable

  # The days that the table keeps a Stop after its end.
  @keep_days 56

  @typedoc """
  A Fact of no one Card that the helper takes: the `Engineers` of a Poller pass, or the `Clock`'s time. The helper
  matches each by its one field, so it names no Fact module.
  """
  @type fact :: %{required(:engineers) => list()} | %{required(:now) => term()}

  @typedoc """
  What the helper keeps between two Facts: the newest Engineers, the time since each Card in Review has its pull
  request green, and the day of the last delete.
  """
  @type t :: %{engineers: list(), green: map(), cleaned_on: term()}

  @typedoc "One row of the `stops` table."
  @type stop :: Conductor.Runtime.Storage.Stop.t()

  @doc "What the helper keeps before its first Fact."
  @spec new() :: t()
  def new, do: %{engineers: [], green: %{}, cleaned_on: nil}

  @doc "The Stops of `card`, the oldest start first, read through `StateKeeper.StopTable`; `:error` when the read fails."
  defdelegate of_card(card), to: StopTable

  @doc """
  Keeps the Engineers of an `Engineers` Fact. At a `Clock` Fact, writes the changes to the Stops at its time of each
  Card that `cards` (the StateKeeper's Cards) holds, that an Engineer runs on, or that has an open Stop, then deletes
  the old Stops once a day.
  """
  @spec update(t(), fact(), map()) :: t()
  def update(stops, %{engineers: engineers}, _cards), do: %{stops | engineers: engineers}

  def update(stops, %{now: now}, cards) do
    green = green_since(cards, stops.green, now)
    record(cards, Map.new(stops.engineers, &{&1.card, &1}), green, now)
    %{stops | green: green, cleaned_on: clean(stops.cleaned_on, now)}
  end

  # A read that fails records nothing at this Clock Fact; StopTable logs it, and the next Clock Fact tries again.
  defp record(cards, engineers, green, now) do
    with {:ok, open} <- StopTable.open(),
         {:ok, errors} <- StopTable.failed_cards() do
      known = %{cards: cards, engineers: engineers, green: green, errors: errors}

      for card <- Enum.uniq(Map.keys(cards) ++ Map.keys(engineers) ++ Map.keys(open)),
          do: StopTable.write(card, open[card], Stops.changes(open[card], view(card, known), now))
    end
  end

  # What the StateKeeper knows of `card` (`Conductor.Core.Stops.view/0`).
  defp view(card, known) do
    %{
      stage: get_in(known.cards, [card, :walk, :stage]),
      closed?: get_in(known.cards, [card, :facts, :card, Access.key(:state)]) == "closed",
      ci: get_in(known.cards, [card, :facts, :pull_request, Access.key(:ci)]),
      unlinked: unlinked(card, get_in(known.cards, [card, :facts, :pull_request])),
      engineer: known.engineers[card],
      green_since: known.green[card],
      conductor_error?: card in known.errors,
      review_spent?: review_spent?(get_in(known.cards, [card, :facts]))
    }
  end

  # True when the code review of the newest commit still blocks after the last fix try (conductor#165).
  defp review_spent?(%{
         code_review: %{commit: head, verdict: "stop"},
         pull_request: %{head: head}
       }),
       do: true

  defp review_spent?(_facts), do: false

  # The open pull request on the Card's branch that the Git host does not link to the Card, or nil (conductor#160).
  defp unlinked(card, %{unlinked: pull}) when is_integer(pull), do: %{card: card, pull: pull}
  defp unlinked(_card, _pull_request), do: nil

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
