defmodule Conductor.Architecture.TimesForPeopleInOwnerZoneTest do
  @moduledoc """
  A time for a person shows in the Owner's time zone (guides/architecture/ui-and-operations.md, section 2;
  conductor#343): no module of lib/ writes a time as UTC text, and only `Conductor.Core.OwnerTime` formats a clock time
  with `Calendar.strftime`, so each time for a person goes through `Conductor.Core.OwnerTime.format/1`.
  """

  use ExUnit.Case, async: true

  @owner_time "lib/conductor/core/owner_time.ex"

  # A `Calendar.strftime` whose format holds an hour, a minute, a second or AM/PM, with or without a flag such as `-`.
  @clock_strftime ~r/Calendar\.strftime\(.*%[-_0^#]?[HIklMSpPTRXcr]/

  test "no module of lib/ writes a time for a person in UTC, or formats a clock time apart from OwnerTime" do
    breaks = Enum.flat_map(Path.wildcard("lib/**/*.{ex,heex}"), &breaks(&1, File.read!(&1)))

    assert breaks == [],
           "A time for a person shows in the Owner's time zone (guides/architecture/ui-and-operations.md, " <>
             "section 2). Format it with Conductor.Core.OwnerTime.format/1:\n" <>
             Enum.join(breaks, "\n")
  end

  # The test checks what `grep -rn 'UTC")' lib` checks (the Card's Success Criteria). A stored time takes the default
  # zone of `DateTime.new!/2`, UTC, and names no zone. A date with no clock time, such as the first day of the
  # burn-down on the Progress page (`"%b %-d"`), is no clock time, so its `Calendar.strftime` does not count.
  test "a UTC format string and a clock time in a strftime outside OwnerTime each count" do
    source = """
    a = Calendar.strftime(at, "%Y-%m-%d %H:%M UTC")
    b = "at " <> time <> " UTC")
    c = Calendar.strftime(at, "%-I:%M %p")
    d = Calendar.strftime(day, "%b %-d")
    """

    assert breaks("lib/conductor/core/fixture.ex", source) == [
             "lib/conductor/core/fixture.ex:1: a = Calendar.strftime(at, \"%Y-%m-%d %H:%M UTC\")",
             "lib/conductor/core/fixture.ex:2: b = \"at \" <> time <> \" UTC\")",
             "lib/conductor/core/fixture.ex:3: c = Calendar.strftime(at, \"%-I:%M %p\")"
           ]

    assert breaks(@owner_time, ~s|Calendar.strftime(at, "%Y-%m-%d %-I:%M %p %Z")|) == []
  end

  defp breaks(path, source) do
    for {line, n} <- source |> String.split("\n") |> Enum.with_index(1),
        line =~ ~s|UTC")| or (path != @owner_time and line =~ @clock_strftime),
        do: "#{path}:#{n}: #{String.trim(line)}"
  end
end
