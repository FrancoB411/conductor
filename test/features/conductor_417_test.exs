defmodule Conductor.Features.Conductor417Test do
  # dendral/conductor#417: the daily and weekly Measures start each day at midnight in the Owner's time zone
  # (`owner_time_zone` in config/config.exs), not at midnight UTC. Times stay UTC; only the day boundary moves
  # (`Conductor.Core.OwnerTime.today/1` and `start_of_day/1`).
  #
  # The scenarios read the periods that `Conductor.Core.Measures.due/1` gives the PerformanceRecorder, and today's
  # hours that `Conductor.Core.Measures.hourly/2` gives the Progress page (conductor#581). The scenario of the old daily
  # count of the milestone went with conductor#487.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: `Conductor.Core.Measures.due/1` reads the Owner's zone from the app's config.
  use Cabbage.Feature, async: false, file: "conductor-417.feature"

  alias Conductor.Core.Measures

  @zone "America/New_York"

  # Scenario: A daily Measure covers the Owner's day

  defgiven ~r/^the time is (?<at>\S+ \S+) UTC\z/, %{at: at}, _ do
    {:ok, %{now: utc(at)}}
  end

  defwhen ~r/^Conductor counts the daily Measure that is due\z/, _, %{now: now} do
    [daily, _weekly] = Measures.due(now)
    {:ok, %{daily: daily}}
  end

  defthen ~r/^its period is (?<period>\S+), from (?<from>\S+ \S+) to (?<to>\S+ \S+) in America\/New_York\z/,
          %{period: period, from: from, to: to},
          %{daily: daily} do
    assert daily.period == period
    assert DateTime.compare(daily.from, owner(from)) == :eq
    assert DateTime.compare(daily.to, owner(to)) == :eq
    # The period stays a UTC time: only where it falls moves.
    assert daily.from.time_zone == "Etc/UTC"
    :ok
  end

  # Scenario: Summer time

  defgiven ~r/^a day in July in America\/New_York\z/, _, _ do
    {:ok, %{day: ~D[2026-07-15]}}
  end

  defwhen ~r/^Conductor counts that day\z/, _, %{day: day} do
    # The Clock Fact of the next morning counts the day before it.
    [daily, _weekly] = Measures.due(~U[2026-07-16 12:00:00Z])
    assert daily.period == Date.to_iso8601(day)
    {:ok, %{daily: daily}}
  end

  defthen ~r/^the day starts at 04:00 UTC, not 05:00\z/, _, %{daily: daily} do
    assert daily.from == ~U[2026-07-15 04:00:00Z]
    assert daily.to == ~U[2026-07-16 04:00:00Z]
    :ok
  end

  # Scenario: Today's hours start at the Owner's midnight

  defwhen ~r/^Conductor slices today into hours\z/, _, %{now: now} do
    today = Measures.today(now)

    inputs =
      Map.merge(today, %{merges: [], starts: %{}, stops: [], delays: [], owner_messages: []})

    {:ok, %{hours: Enum.map(Measures.hourly(inputs, now), & &1.at)}}
  end

  defthen ~r/^the first hour starts at (?<first>\S+ \S+) in America\/New_York, and the last at (?<last>\S+)\z/,
          %{first: first, last: last},
          %{hours: hours} do
    assert hd(hours) == owner(first)
    [date, _time] = String.split(first, " ")
    assert List.last(hours) == owner("#{date} #{last}")
    # One hour each, from midnight EST, 05:00 UTC.
    assert length(hours) == 11
    :ok
  end

  defp utc(text), do: DateTime.from_iso8601(text <> ":00Z") |> elem(1)

  defp owner(text) do
    [date, time] = String.split(text, " ")

    Date.from_iso8601!(date)
    |> DateTime.new!(Time.from_iso8601!(time <> ":00"), @zone)
    |> DateTime.shift_zone!("Etc/UTC")
  end
end
