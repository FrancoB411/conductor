defmodule Conductor.Runtime.StateKeeper.StopRecorder do
  @moduledoc """
  The helper of the StateKeeper that writes the Stops of each Card in the `stops` table (conductor#53;
  docs/decisions/0024-record-stops-before-checks.md), as the harness's WaitRecorder helps its StateKeeper. Only the
  StateKeeper calls it, so the StateKeeper stays the one owner of the table (guides/architecture/boundary.md, rule 11).

  At each Clock Fact it builds the view of each Card, asks `Conductor.Core.Stops` for the changes, and writes them. It
  writes only the `stops` table: no Fact, no Event, no Command.

  It owns the size of the table (guides/architecture/capacity.md): one open Stop for each Card at most (a unique index),
  and once a day it deletes the Stops that ended more than 56 days ago (`Conductor.Runtime.Storage.Stop` states the
  size). The time since a green pull request waits in Review stays in the StateKeeper's memory only: a restart starts
  its Time budget again.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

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

  @doc "What the helper keeps before its first Fact."
  @spec new() :: t()
  def new, do: %{engineers: [], green: %{}, cleaned_on: nil}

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

  defp record(cards, engineers, green, now) do
    open = open_stops()
    errors = failed_commands()

    for card <- Enum.uniq(Map.keys(cards) ++ Map.keys(engineers) ++ Map.keys(open)) do
      view = view(cards[card], engineers[card], green[card], card in errors)
      Enum.each(Stops.changes(open[card], view, now), &write(&1, card, open[card]))
    end
  end

  defp view(card, engineer, green_since, error?) do
    %{
      stage: get_in(card, [:walk, :stage]),
      ci: get_in(card, [:facts, :pull_request, Access.key(:ci)]),
      engineer: engineer,
      green_since: green_since,
      conductor_error?: error?
    }
  end

  defp open_stops,
    do: Map.new(Repo.all(from(stop in Stop, where: is_nil(stop.ended_at))), &{&1.card, &1})

  # Deletes the Stops that ended more than 56 days before `now`, once a day: it returns the day of the last delete.
  defp clean(cleaned_on, now) do
    today = DateTime.to_date(now)

    if cleaned_on != today do
      oldest = DateTime.add(now, -@keep_days, :day)
      Repo.delete_all(from(stop in Stop, where: stop.ended_at < ^oldest))
    end

    today
  end

  # The time since each Card in Review has its pull request green: kept from the last Clock Fact, else now.
  defp green_since(cards, green, now) do
    for {card,
         %{facts: %{pull_request: %{ci: "success", merged: false}}, walk: %{stage: :review}}} <-
          cards,
        into: %{},
        do: {card, Map.get(green, card, now)}
  end

  defp write({:end, at, by}, _card, open),
    do: Repo.update!(Ecto.Changeset.change(open, ended_at: at, ended_by: by))

  defp write({:start, fields}, card, _open),
    do: Repo.insert!(struct!(Stop, Map.put(fields, :card, card)))

  # The Cards of the Commands that failed and that Oban runs again. The StateKeeper reads Oban's jobs table as the
  # store's only reader (guides/architecture/boundary.md, rule 11).
  defp failed_commands do
    Repo.all(
      from(job in "oban_jobs",
        where: job.worker == "Conductor.Runtime.ObanUniqueJob" and job.state == "retryable",
        select: fragment("json_extract(?, '$.card')", job.args),
        distinct: true
      )
    )
  end
end
