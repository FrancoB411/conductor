defmodule Conductor.Core.CapacityTest do
  # conductor#669: each capacity signal against its budget.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Capacity
  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Core.Events.CapacityChanged
  alias Conductor.Inputs.Sensors.Capacity.Queries

  doctest Capacity

  @now 1_798_227_000
  @day 86_400

  defp signal(samples, kind \\ :memory),
    do: %{id: "server #{kind}", kind: kind, samples: samples}

  # The samples of `hours` on a straight line, one each 5 minutes, up to `now`.
  defp line(from, to, hours \\ 24, now \\ @now) do
    steps = max(hours * 12, 1)
    for n <- 0..steps, do: {now - (steps - n) * 300, from + (to - from) * n / steps}
  end

  defp put(kept, signals, told, missing \\ []),
    do: Crossings.put(kept, %{signals: signals, missing: missing}, told)

  # The enforced rule of the Card: "Every capacity signal has a budget".
  test "each signal of the Capacity Sensor has a budget, and each budget has a signal" do
    budgets = Application.fetch_env!(:conductor, Capacity)[:budgets]
    signals = for {kind, _query} <- Queries.all(), do: kind

    # The two of CI come from `Conductor.Core.CiCatalog` (conductor#670). Only a chart reads `cpu` (conductor#732).
    assert Enum.sort([:cpu, :ci_queue, :ci_idle | signals]) == Enum.sort(Map.keys(budgets))
    for kind <- signals, do: assert(Capacity.budget(kind) > 0)
  end

  describe "state/2" do
    test "Boundaries: 80% of the budget warns, and the budget itself is not past it" do
      # The budget of the memory is 85, so 68 is 80% of it.
      assert Capacity.state(signal(line(67.9, 67.9)), nil) == :ok
      assert Capacity.state(signal(line(68, 68)), nil) == :warn
      assert Capacity.state(signal(line(85, 85)), nil) == :warn
      assert Capacity.state(signal(line(85.1, 85.1)), nil) == :over
    end

    test "Boundaries: a warning ends only under 75% of the budget" do
      # 63.75 is 75% of 85, and 76.5 is 90% of it.
      for before <- [:warn, :over],
          do: assert(Capacity.state(signal(line(63.75, 63.75)), before) == :warn)

      assert Capacity.state(signal(line(63.7, 63.7)), :warn) == :ok
      assert Capacity.state(signal(line(63.75, 63.75)), :ok) == :ok
    end

    test "Boundaries: a signal past its budget stays so down to 90% of it" do
      assert Capacity.state(signal(line(76.5, 76.5)), :over) == :over
      assert Capacity.state(signal(line(76.4, 76.4)), :over) == :warn
      assert Capacity.state(signal(line(76.5, 76.5)), :warn) == :warn
    end

    test "Boundaries: a learned budget warns from 90% and ends under 85%, and gives nothing under 1 minute" do
      learned = &%{id: "CI job a", kind: :ci_learned, limit: &2, samples: [{@now, &1}]}

      for {value, before, state} <- [
            {8.9, nil, :ok},
            {9.0, nil, :warn},
            {8.5, :warn, :warn},
            {8.4, :warn, :ok},
            {10.1, nil, :over},
            {9.0, :over, :over}
          ],
          do: assert(Capacity.state(learned.(value, 10), before) == state)

      # A job of 5 seconds that takes 50 is past its budget, and still freezes no Card.
      for before <- [nil, :warn, :over],
          do: assert(Capacity.state(learned.(50 / 60, 0.1), before) == :ok)

      assert Capacity.fell_back?(learned.(50 / 60, 0.1), 50 / 60)
      assert Capacity.state(learned.(1.0, 0.1), nil) == :over
    end

    test "Boundaries: a job that waits while the runner runs nothing warns from 10 of 30 minutes" do
      idle = &%{id: "CI runner", kind: :ci_idle, samples: [{@now, &1}]}

      for {value, state} <- [{9.9, :ok}, {10.0, :warn}, {30.0, :warn}, {30.1, :over}],
          do: assert(Capacity.state(idle.(value), nil) == state)

      assert Capacity.state(idle.(0.0), :over) == :ok
    end

    test "a trend that crosses the budget within 24 hours warns, and a slower one does not" do
      # 26 points in 24 hours: 19 more points take about 18 hours. 10 points in 24 hours take 45 hours.
      assert Capacity.state(signal(line(40, 66)), nil) == :warn
      assert Capacity.state(signal(line(56, 66)), nil) == :ok
      assert Capacity.state(signal(line(66, 40)), nil) == :ok
    end

    test "One: a single sample, or samples of less than 12 hours, have no trend" do
      assert Capacity.state(signal([{@now, 40.0}]), nil) == :ok
      assert Capacity.state(signal([{@now, 90.0}]), nil) == :over
      assert Capacity.state(signal(line(10, 60, 11)), nil) == :ok
      assert Capacity.state(signal(line(10, 60, 12)), nil) == :warn
    end

    property "each signal is :over past its budget, :warn from 80% of it, and else :ok or a trend or a warning before" do
      check all(
              kind <- member_of(for({kind, _query} <- Queries.all(), do: kind)),
              shares <- list_of(float(min: 0.0, max: 2.0), min_length: 1, max_length: 40),
              before <- member_of([nil, :ok, :warn, :over])
            ) do
        budget = Capacity.budget(kind)
        count = length(shares)

        samples =
          for {share, n} <- Enum.with_index(shares, 1),
              do: {@now - (count - n) * 3600, share * budget}

        signal = signal(samples, kind)
        {_at, value} = List.last(samples)
        state = Capacity.state(signal, before)

        cond do
          value > budget -> assert state == :over
          before == :over and value >= budget * 0.9 -> assert state == :over
          value >= budget * 0.8 -> assert state == :warn
          Capacity.crosses_in(signal) != nil -> assert state == :warn
          before in [:warn, :over] and value >= budget * 0.75 -> assert state == :warn
          true -> assert state == :ok
        end

        # A trend counts only when it crosses within 24 hours.
        assert Capacity.crosses_in(signal) in [nil | Enum.to_list(0..@day)]
      end
    end
  end

  describe "Crossings.put/3" do
    test "Zero: no signal keeps nothing and gives no Event" do
      assert put(%{}, [], %{}) == {%{}, []}
    end

    test "the same :over signal tells the Owner once, and each new crossing once more" do
      over = signal(line(60, 60, 24) ++ [{@now + 300, 90.0}])
      {kept, [%CapacityChanged{crossed: [crossing]}]} = put(%{}, [over], %{})
      assert crossing.signal == "server memory"
      assert crossing.at == @now + 300

      # Three more samples past the budget: nothing new.
      still = signal(over.samples ++ for(n <- 2..4, do: {@now + n * 300, 91.0}))
      assert {kept, []} = put(kept, [still], %{})

      # It fell back between two reads, and crossed again: the next read sees both.
      again = signal(still.samples ++ [{@now + 1500, 76.0}, {@now + 1800, 92.0}])
      assert {_kept, [%{crossed: [%{at: at}]}]} = put(kept, [again], %{})
      assert at == @now + 1800
    end

    test "after a restart, a crossing that the Owner heard of gives no second message" do
      over = signal(line(90, 90))
      assert Crossings.untold(%{}, [over]) == ["server memory"]

      # The Owner heard of it 3 days ago, and the signal never fell back.
      told = %{"server memory" => @now - 3 * @day}
      assert {kept, [%{crossed: []}]} = put(%{}, [over], told)
      assert kept["server memory"].state == :over
      assert Crossings.untold(kept, [over]) == []

      # It fell back after the Owner heard of it: this is a new crossing.
      fell = signal(List.replace_at(line(90, 90), 100, {@now - 188 * 300, 20.0}))
      assert {_kept, [%{crossed: [_one]}]} = put(%{}, [fell], told)
    end

    test "a signal that moves around its budget sends one message, also over a restart between 90% and 100% of it" do
      read = fn samples, value -> samples ++ [{elem(List.last(samples), 0) + 600, value}] end
      first = line(60, 60) ++ [{@now + 600, 86.0}]
      {kept, [%{crossed: [%{at: at}]}]} = put(%{}, [signal(first)], %{})

      under = read.(first, 78.0)
      assert {kept, []} = put(kept, [signal(under)], %{})
      assert kept["server memory"].state == :over
      assert {_kept, []} = put(kept, [signal(read.(under, 86.0))], %{})

      # A restart while the signal is at 78%: the Action log tells of the message, so the signal stays `:over`.
      assert Crossings.untold(%{}, [signal(under)]) == ["server memory"]
      assert {kept, [%{crossed: []}]} = put(%{}, [signal(under)], %{"server memory" => at})
      assert kept["server memory"].state == :over
      assert {_kept, []} = put(kept, [signal(read.(under, 86.0))], %{})
    end

    test "a signal that rests near its budget for more than a day after it fell back sends a message when it crosses" do
      {kept, [%{crossed: [_one]}]} = put(%{}, [signal(line(90, 90))], %{})
      {kept, _events} = put(kept, [signal(line(70, 70, 24, @now + @day))], %{})
      {kept, _events} = put(kept, [signal(line(80, 80, 24, @now + 3 * @day))], %{})
      crossed = line(80, 80, 24, @now + 3 * @day) ++ [{@now + 3 * @day + 300, 86.0}]
      assert {_kept, [%{crossed: [_two]}]} = put(kept, [signal(crossed)], %{})
    end

    test "a signal with no data is kept under its own name, gives one Event, and leaves when the data comes" do
      {kept, [%{crossed: []}]} = put(%{}, [], %{}, ["server load"])

      assert %{"server load data" => %{state: :no_data, words: "server load has no data" <> _}} =
               kept

      assert {^kept, []} = put(kept, [], %{}, ["server load"])
      load = %{id: "server load", kind: :load, samples: line(0.5, 0.5)}
      assert {%{"server load" => %{state: :ok}} = kept, [%{crossed: []}]} = put(kept, [load], %{})
      assert map_size(kept) == 1
    end

    test "Exceptions: a failed read of what the Owner heard sends nothing, and the next read asks again" do
      over = signal(line(90, 90))
      {kept, [%{crossed: []}]} = put(%{}, [over], %{"server memory" => :unknown})
      assert Crossings.untold(kept, [over]) == ["server memory"]

      assert {_kept, [%{crossed: [_one]}]} =
               put(kept, [over], %{"server memory" => nil})
    end

    test "ended/3 gives the first fall back after the message, once, also for a signal under its budget" do
      told = %{"server memory" => @now}

      fell =
        signal([{@now - 300, 10.0}, {@now + 300, 76.5}, {@now + 600, 20.0}, {@now + 900, 9.0}])

      assert Crossings.ended(%{}, [fell], told) == [{"server memory", @now + 600}]

      {kept, _events} = put(%{}, [fell], told)
      assert Crossings.ended(kept, [fell], %{}) == []

      # No fall back, no message, or an unknown one: nothing ended.
      assert Crossings.ended(%{}, [signal(line(90, 90))], told) == []

      for none <- [nil, :unknown],
          do: assert(Crossings.ended(%{}, [fell], %{"server memory" => none}) == [])
    end

    test "Conductor asks once for a signal under its budget, and a signal that is gone leaves" do
      ok = signal(line(10, 10))
      assert Crossings.untold(%{}, [ok]) == ["server memory"]
      {kept, []} = put(%{}, [ok], %{})
      assert Crossings.untold(kept, [ok]) == []
      {warned, [%{crossed: []}]} = put(kept, [signal(line(70, 70))], %{})
      assert {%{}, [%{crossed: []}]} = put(warned, [], %{})
    end

    test "Many: the words of a load and of a container show their own budget" do
      load = %{id: "server load", kind: :load, samples: line(1.62, 1.62)}

      {kept, [%{crossed: [crossing]}]} = put(%{}, [load], %{})

      assert kept["server load"].words ==
               "server load at 1.62 of 1.5 per CPU thread (108% of budget)"

      assert crossing.text =~ "server load at 1.62 of 1.5"

      container = %{id: "server container app memory", kind: :container, samples: line(80, 80)}
      {kept, _events} = put(%{}, [container], %{})

      assert kept["server container app memory"].words ==
               "server container app memory at 80% of 90% (89% of budget)"
    end

    test "Many: the words of CI are times, and the runner has its own words" do
      ci = [
        %{id: "CI job a", kind: :ci_job, limit: 5, samples: [{@now, 4.5}]},
        %{id: "CI job b", kind: :ci_learned, limit: 0.75, samples: [{@now, 0.5}]},
        %{id: "CI queue wait", kind: :ci_queue, samples: [{@now, 6.0}]},
        %{id: "CI runner", kind: :ci_idle, samples: [{@now, 12.9}]}
      ]

      {kept, [%{crossed: [_queue]}]} = put(%{}, ci, %{})

      assert Map.new(kept, fn {id, %{words: words}} -> {id, words} end) == %{
               "CI job a" => "CI job a at 4 min 30 s of 5 min (90% of budget)",
               "CI job b" => "CI job b at 30 s of 45 s (67% of budget)",
               "CI queue wait" => "CI queue wait at 6 min of 5 min (120% of budget)",
               "CI runner" => "a CI job waits 12 minutes and the runner runs nothing"
             }
    end

    test "Boundaries: a trend that crosses within the hour reads about 1 hour" do
      {kept, _events} = put(%{}, [signal(line(5, 84.9))], %{})
      assert kept["server memory"].words =~ "reaches 85% in about 1 hour"
      refute kept["server memory"].words =~ "hours"
    end
  end
end
