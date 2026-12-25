defmodule Conductor.Laws.OneMessageForEachCrossingTest do
  @moduledoc """
  The law `OneMessageForEachCrossing` (conductor#669): for any values of a capacity signal, any reads of them and any
  restarts, the Owner hears of the signal only past its budget, and at most once until it falls back.

  - A read gives a message only when the newest value is past the budget.
  - Two messages have a value under 90% of the budget between them, so a value that moves around the budget sends one.
  - A read past the budget always has a message since the last value under 90% of it.

  Each read gives the samples of the last 24 hours only, over up to 10 days, so a fall back can be older than each sample
  that a read gives. The law holds for reads at most 24 hours apart: a longer gap hides the values between two reads.

  The property drives `Crossings.untold/2`, `Crossings.ended/3` and `Crossings.put/3` of `Conductor.Core.Capacity`, and
  `Conductor.Core.CommandPicker.over_budget/1`. It holds the messages and the fall backs as the Action log does, so a
  restart forgets the rest. The rule uses `Enum` and floats, so Lynx does not
  translate it, and Lean checks no proof of this law: the property test is the law. The default `mix test` runs it.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Capacity
  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Core.CommandPicker
  alias Conductor.LawCases

  @signal "server memory"
  # One sample each 4 hours, so a read gives 7 samples.
  @step 4 * 3600
  @window 7

  #   Rule: The Owner hears of each crossing of a budget once
  #     Given any values of a signal, any reads of them and any restarts
  #     Then the messages and the crossings alternate, and no message comes under the budget
  property "OneMessageForEachCrossing: one message for each crossing, and none within the budget" do
    check all(
            steps <-
              list_of(
                {value(), member_of([:none, :read, :restart_and_read])},
                min_length: 1,
                max_length: 60
              ),
            max_runs: LawCases.max_runs(2_000)
          ) do
      samples = for {{value, _act}, n} <- Enum.with_index(steps), do: {n * @step, value}

      acts =
        for {{_value, act}, n} <- Enum.with_index(steps, 1),
            act = if(act == :none and rem(n, 3) == 0, do: :read, else: act),
            act != :none,
            do: {act, n}

      {_kept, _log, told} = Enum.reduce(acts, {%{}, nil, []}, &read(&1, &2, samples))

      # Each message has a value under 90% of the budget between it and the one before.
      for {before, next} <- Enum.zip(told, Enum.drop(told, 1)),
          do: assert(fell_back?(samples, before, next), "two messages for one crossing")
    end
  end

  # Most values are at 90% of the budget or more, so many runs hold a whole day with no fall back.
  defp value, do: frequency([{1, integer(60..76)}, {7, integer(77..100)}])

  # One read after the first `count` samples. After a restart Conductor knows only `log`, what its Action log tells: the
  # time of the message that still counts, or nil.
  defp read({act, count}, {kept, log, told}, samples) do
    kept = if act == :restart_and_read, do: %{}, else: kept
    seen = Enum.take(samples, count)
    signal = %{id: @signal, kind: :memory, samples: Enum.take(seen, -@window)}
    {at, _value} = List.last(seen)

    from_log = Map.new(Crossings.untold(kept, [signal]), &{&1, log})
    log = if Crossings.ended(kept, [signal], from_log) == [], do: log
    {kept, events} = Crossings.put(kept, %{signals: [signal], missing: []}, from_log)
    commands = Enum.flat_map(events, &CommandPicker.over_budget/1)

    new = told(commands, at)
    told = told ++ new
    assert_told(told, commands, seen)
    {kept, List.last(new) || log, told}
  end

  # The time of the one message, or none.
  defp told([], _at), do: []

  defp told([command], at) do
    assert %{command: :report_delay, card: @signal} = command
    assert command.fingerprint == "#{@signal}:over:#{at}"
    [at]
  end

  # A message comes only past the budget. Past it, the Owner heard of it since the last value under 90% of it.
  defp assert_told(told, commands, samples) do
    {at, value} = List.last(samples)

    if value > Capacity.budget(:memory),
      do: assert(told != [] and not fell_back?(samples, List.last(told), at)),
      else: assert(commands == [])
  end

  defp fell_back?(samples, from, to),
    do:
      Enum.any?(samples, fn {at, value} ->
        at > from and at <= to and Capacity.fell_back?(:memory, value)
      end)
end
