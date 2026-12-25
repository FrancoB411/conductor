defmodule Conductor.Core.OwnerTimeTest do
  # conductor#343: each time for a person shows in the Owner's time zone, America/New_York in config/config.exs.
  # conductor#417: each day for a person starts at the Owner's midnight. Conductor stores and compares times in UTC;
  # only what a person reads moves to the Owner's zone.
  use ExUnit.Case, async: true

  alias Conductor.Core.OwnerTime
  alias Conductor.Core.ZoneDay

  doctest OwnerTime
  doctest ZoneDay

  # The calls of lib/ that may take a date from a UTC time with `DateTime.to_date/1` or `Date.utc_today/0`: each one
  # names its reason. A date for a person comes from `OwnerTime.today/1`.
  @allowed_utc_dates %{
    # `today/1` itself: it shifts the time to the Owner's zone first.
    "lib/conductor/core/owner_time.ex" => 1,
    # The ISO week of each refactor round, a key for the TechLead's ranking that no person reads as a date.
    "lib/conductor/core/refactor_list.ex" => 2,
    # The day of each count of the refusals: card conductor#761 asks for the day in UTC, and the TechLead reads the
    # sum of whole days, not the date of an event.
    "lib/conductor/runtime/state_keeper/refusal_table.ex" => 3,
    # The once-a-day delete of old Stops and the old Action log: a guard against a second delete, not a date to read.
    "lib/conductor/runtime/state_keeper/stop_recorder.ex" => 1
  }

  @utc_date ~r/DateTime\.to_date\(|Date\.utc_today\(|\|>\s*DateTime\.to_date\(\)/

  test "the hour before and after the change to summer time keeps its zone" do
    # Sun 2026-03-08: the clocks of New York go from 2:00 AM EST to 3:00 AM EDT.
    assert OwnerTime.format(~U[2026-03-08 06:59:00Z]) == "2026-03-08 1:59 AM EST"
    assert OwnerTime.format(~U[2026-03-08 07:00:00Z]) == "2026-03-08 3:00 AM EDT"
  end

  test "midnight and noon read as 12" do
    assert OwnerTime.format(~U[2026-12-08 05:00:00Z]) == "2026-12-08 12:00 AM EST"
    assert OwnerTime.format(~U[2026-12-08 17:05:00Z]) == "2026-12-08 12:05 PM EST"
  end

  describe "today/1" do
    test "the Owner's date changes at the Owner's midnight, in winter and in summer" do
      assert OwnerTime.today(~U[2026-12-10 04:59:59Z]) == ~D[2026-12-09]
      assert OwnerTime.today(~U[2026-12-10 05:00:00Z]) == ~D[2026-12-10]
      assert OwnerTime.today(~U[2026-07-16 03:59:59Z]) == ~D[2026-07-15]
      assert OwnerTime.today(~U[2026-07-16 04:00:00Z]) == ~D[2026-07-16]
    end
  end

  describe "start_of_day/1" do
    test "gives a UTC time, and today/1 of it is the same date, on each day of a year" do
      for n <- 0..365 do
        date = Date.add(~D[2026-01-01], n)
        start = OwnerTime.start_of_day(date)
        assert start.time_zone == "Etc/UTC"
        assert OwnerTime.today(start) == date
        assert OwnerTime.today(DateTime.add(start, -1)) == Date.add(date, -1)
      end
    end

    test "a switch that skips midnight starts the day after the gap; one that repeats it, at the first" do
      # Santiago skips 00:00 to 01:00 on 2026-09-06; Havana repeats 00:00 to 01:00 on 2026-11-01.
      # Santiago's first time of the day is 01:00 -03; Havana's first midnight is 00:00 CDT, -04.
      assert ZoneDay.start(~D[2026-09-06], "America/Santiago") == ~U[2026-09-06 04:00:00Z]
      assert ZoneDay.start(~D[2026-11-01], "America/Havana") == ~U[2026-11-01 04:00:00Z]
    end
  end

  # The architecture check of the rule (conductor#417): no module of lib/ takes a date for a person from a UTC time.
  test "only the allowed calls of lib/ take a date from a UTC time" do
    counts =
      for path <- Path.wildcard("lib/**/*.{ex,heex}"),
          count = utc_dates(File.read!(path)),
          count > 0,
          into: %{},
          do: {path, count}

    assert counts == @allowed_utc_dates,
           "A date for a person starts at the Owner's midnight: take it with Conductor.Core.OwnerTime.today/1. " <>
             "A UTC date that no person reads goes into @allowed_utc_dates with its reason. Found: " <>
             inspect(counts)
  end

  test "the check counts each form of a UTC date" do
    source = """
    a = DateTime.to_date(now)
    b = now |> DateTime.to_date()
    c = Date.utc_today()
    d = OwnerTime.today(now)
    """

    assert utc_dates(source) == 3
  end

  defp utc_dates(source), do: length(Regex.scan(@utc_date, source))
end
