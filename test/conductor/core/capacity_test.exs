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

  # The enforced rule of the Card: "Every capacity signal has a budget".
  test "each signal of the Capacity Sensor has a budget, and each budget has a signal" do
    budgets = Application.fetch_env!(:conductor, Capacity)[:budgets]
    signals = for {kind, _query} <- Queries.all(), do: kind

    assert Enum.sort(signals) == Enum.sort(Map.keys(budgets))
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
      # 63.75 is 75% of 85.
      for before <- [:warn, :over],
          do: assert(Capacity.state(signal(line(63.75, 63.75)), before) == :warn)

      assert Capacity.state(signal(line(63.7, 63.7)), :warn) == :ok
      assert Capacity.state(signal(line(63.75, 63.75)), :ok) == :ok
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
      assert Crossings.put(%{}, [], %{}) == {%{}, []}
    end

    test "the same :over signal tells the Owner once, and each new crossing once more" do
      over = signal(line(60, 60, 24) ++ [{@now + 300, 90.0}])
      {kept, [%CapacityChanged{crossed: [crossing]}]} = Crossings.put(%{}, [over], %{})
      assert crossing.signal == "server memory"
      assert crossing.at == @now + 300

      # Three more samples past the budget: nothing new.
      still = signal(over.samples ++ for(n <- 2..4, do: {@now + n * 300, 91.0}))
      assert {kept, []} = Crossings.put(kept, [still], %{})

      # It fell back between two reads, and crossed again: the next read sees both.
      again = signal(still.samples ++ [{@now + 1500, 80.0}, {@now + 1800, 92.0}])
      assert {_kept, [%{crossed: [%{at: at}]}]} = Crossings.put(kept, [again], %{})
      assert at == @now + 1800
    end

    test "after a restart, a crossing that the Owner heard of gives no second message" do
      over = signal(line(90, 90))
      assert Crossings.untold(%{}, [over]) == ["server memory"]

      # The Owner heard of it 3 days ago, and the signal never fell back.
      told = %{"server memory" => @now - 3 * @day}
      assert {kept, [%{crossed: []}]} = Crossings.put(%{}, [over], told)
      assert kept["server memory"].state == :over
      assert Crossings.untold(kept, [over]) == []

      # It fell back after the Owner heard of it: this is a new crossing.
      fell = signal(List.replace_at(line(90, 90), 100, {@now - 188 * 300, 20.0}))
      assert {_kept, [%{crossed: [_one]}]} = Crossings.put(%{}, [fell], told)
    end

    test "Exceptions: a failed read of what the Owner heard sends nothing, and the next read asks again" do
      over = signal(line(90, 90))
      {kept, [%{crossed: []}]} = Crossings.put(%{}, [over], %{"server memory" => :unknown})
      assert Crossings.untold(kept, [over]) == ["server memory"]

      assert {_kept, [%{crossed: [_one]}]} =
               Crossings.put(kept, [over], %{"server memory" => nil})
    end

    test "a signal under its budget asks for nothing, and a signal that is gone leaves" do
      ok = signal(line(10, 10))
      assert Crossings.untold(%{}, [ok]) == []
      {kept, []} = Crossings.put(%{}, [ok], %{})
      {warned, [%{crossed: []}]} = Crossings.put(kept, [signal(line(70, 70))], %{})
      assert {%{}, [%{crossed: []}]} = Crossings.put(warned, [], %{})
    end

    test "Many: the words of a load and of a container show their own budget" do
      load = %{id: "server load", kind: :load, samples: line(0.93, 0.93)}

      {kept, [%{crossed: [crossing]}]} = Crossings.put(%{}, [load], %{})

      assert kept["server load"].words ==
               "server load at 0.93 of 0.9 per CPU thread (103% of budget)"

      assert crossing.text =~ "server load at 0.93 of 0.9"

      container = %{id: "server container app memory", kind: :container, samples: line(80, 80)}
      {kept, _events} = Crossings.put(%{}, [container], %{})

      assert kept["server container app memory"].words ==
               "server container app memory at 80% of 90% (89% of budget)"
    end

    test "Boundaries: a trend that crosses within the hour reads about 1 hour" do
      {kept, _events} = Crossings.put(%{}, [signal(line(5, 84.9))], %{})
      assert kept["server memory"].words =~ "reaches 85% in about 1 hour"
      refute kept["server memory"].words =~ "hours"
    end
  end
end
