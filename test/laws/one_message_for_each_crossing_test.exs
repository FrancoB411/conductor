defmodule Conductor.Laws.OneMessageForEachCrossingTest do
  @moduledoc """
  The law `OneMessageForEachCrossing` (conductor#669): for any values of a capacity signal, any reads of them and any
  restarts, the Owner hears of the signal only past its budget, and at most once until it falls back.

  - A read gives a message only when the newest value is past the budget.
  - Two messages have a value under 90% of the budget between them, so a value that moves around the budget sends one.
  - A read past the budget always has a message since the last value under 90% of it.

  The property drives `Conductor.Core.Capacity.Crossings.put/3` and `Conductor.Core.CommandPicker.over_budget/1`. It holds the
  messages as the Action log does, so a restart forgets the rest. The rule uses `Enum` and floats, so Lynx does not
  translate it, and Lean checks no proof of this law: the property test is the law. The default `mix test` runs it.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Capacity
  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Core.CommandPicker
  alias Conductor.LawCases

  @signal "server memory"
  @step 300

  #   Rule: The Owner hears of each crossing of a budget once
  #     Given any values of a signal, any reads of them and any restarts
  #     Then the messages and the crossings alternate, and no message comes under the budget
  property "OneMessageForEachCrossing: one message for each crossing, and none within the budget" do
    check all(
            steps <-
              list_of(
                {integer(60..100), member_of([:none, :read, :restart_and_read])},
                min_length: 1,
                max_length: 60
              ),
            max_runs: LawCases.max_runs(2_000)
          ) do
      samples = for {{value, _act}, n} <- Enum.with_index(steps), do: {n * @step, value}
      acts = for {{_value, act}, n} <- Enum.with_index(steps, 1), act != :none, do: {act, n}

      {_kept, told} = Enum.reduce(acts, {%{}, []}, &read(&1, &2, samples))

      # Each message has a value under 90% of the budget between it and the one before.
      for {before, next} <- Enum.zip(told, Enum.drop(told, 1)),
          do: assert(fell_back?(samples, before, next), "two messages for one crossing")
    end
  end

  # One read of the first `count` samples. After a restart Conductor knows only the messages.
  defp read({act, count}, {kept, told}, samples) do
    kept = if act == :restart_and_read, do: %{}, else: kept
    signal = %{id: @signal, kind: :memory, samples: Enum.take(samples, count)}
    {at, _value} = List.last(signal.samples)

    {kept, events} =
      Crossings.put(kept, %{signals: [signal], missing: []}, %{@signal => List.last(told)})

    commands = Enum.flat_map(events, &CommandPicker.over_budget/1)

    told = told ++ told(commands, at)
    assert_told(told, commands, signal.samples)
    {kept, told}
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
