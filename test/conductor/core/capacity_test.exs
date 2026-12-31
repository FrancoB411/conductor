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

  defp put(kept, signals, missing \\ []),
    do: Crossings.put(kept, %{signals: signals, missing: missing})

  # `put/2` with the words of `kept`, which name the newest value.
  defp same_words(kept, signals) do
    {new, events} = put(kept, signals)
    {Map.new(new, fn {id, entry} -> {id, %{entry | words: kept[id].words}} end), events}
  end

  # The enforced rule of the Card: "Every capacity signal has a budget".
  test "each signal of the Capacity Sensor has a budget, and each budget has a signal" do
    budgets = Application.fetch_env!(:conductor, Capacity)[:budgets]
    signals = for {kind, _query} <- Queries.all(), do: kind

    # The two of CI come from `Conductor.Core.CiCatalog` (conductor#670).
    assert Enum.sort([:ci_queue, :ci_idle | signals]) == Enum.sort(Map.keys(budgets))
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

    test "Boundaries: the processors warn from their budget of 90%, and end under 81% (conductor#801)" do
      for {value, before, state} <- [
            {89.9, nil, :ok},
            {90.0, nil, :warn},
            {90.1, nil, :over},
            {81.0, :over, :over},
            {81.0, :warn, :warn},
            {80.9, :over, :ok},
            {80.9, :warn, :ok}
          ],
          do: assert(Capacity.state(signal([{@now, value}], :cpu), before) == state)
    end

    # Their trend gives no warning: the same line warns for the memory.
    property "processors under the limit start no warning, whatever their last 24 hours (conductor#801)" do
      assert Capacity.state(signal(line(40, 66), :memory), nil) == :warn
      assert Capacity.state(signal(line(40, 66), :cpu), nil) == :ok

      check all(
              values <- list_of(float(min: 0.0, max: 100.0), max_length: 40),
              newest <- float(min: 0.0, max: 89.9),
              before <- member_of([nil, :ok])
            ) do
        samples =
          for {value, n} <- Enum.with_index([newest | Enum.reverse(values)]),
              do: {@now - n * 3600, value}

        assert Capacity.state(signal(Enum.reverse(samples), :cpu), before) == :ok
      end
    end

    property "each signal is :over past its budget, :warn from its level, and else :ok or a trend or a warning before" do
      levels = Application.fetch_env!(:conductor, Capacity)[:levels]

      check all(
              kind <- member_of(for({kind, _query} <- Queries.all(), do: kind)),
              shares <- list_of(float(min: 0.0, max: 2.0), min_length: 1, max_length: 40),
              before <- member_of([nil, :ok, :warn, :over])
            ) do
        budget = Capacity.budget(kind)
        level = Map.get(levels, kind, levels.default)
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
          value >= budget * level.warn -> assert state == :warn
          Capacity.crosses_in(signal) != nil -> assert state == :warn
          before in [:warn, :over] and value >= budget * level.until -> assert state == :warn
          true -> assert state == :ok
        end

        # A trend counts only when it crosses within 24 hours.
        assert Capacity.crosses_in(signal) in [nil | Enum.to_list(0..@day)]
      end
    end
  end

  describe "Crossings.put/2" do
    test "Zero: no signal keeps nothing and gives no Event" do
      assert put(%{}, []) == {%{}, []}
    end

    # conductor#782: the TechLead gets one new item for each crossing, and a noisy load no row of them.
    test "a signal that moves around its budget gives one Event, until it falls under 90% of its budget" do
      read = fn value -> [signal([{@now, value}])] end
      {kept, [%CapacityChanged{shown: %{"server memory" => :over}}]} = put(%{}, read.(90.0))

      for value <- [91.0, 78.0, 86.0], do: assert({^kept, []} = same_words(kept, read.(value)))

      {kept, [%{shown: %{"server memory" => :warn}}]} = put(kept, read.(76.0))
      assert {_kept, [%{shown: %{"server memory" => :over}}]} = put(kept, read.(86.0))
    end

    test "a signal with no data is kept under its own name, gives one Event, and leaves when the data comes" do
      {kept, [%{shown: %{"server cpu data" => :no_data}}]} = put(%{}, [], ["server cpu"])

      assert %{
               "server cpu data" => %{
                 state: :no_data,
                 words: "the metrics store has no data of server cpu" <> _
               }
             } = kept

      assert {^kept, []} = put(kept, [], ["server cpu"])
      cpu = signal(line(5, 5), :cpu)
      assert {%{"server cpu" => %{state: :ok}} = kept, [%{shown: shown}]} = put(kept, [cpu])
      assert shown == %{}
      assert map_size(kept) == 1
    end

    test "a signal that is gone leaves" do
      {warned, [%{shown: %{"server memory" => :warn}}]} = put(%{}, [signal(line(70, 70))])
      assert {%{}, [%{shown: shown}]} = put(warned, [])
      assert shown == %{}
    end

    # A version before conductor#801 kept a warning of the kind `load`, which no read gives any more.
    test "a kept warning of the load ends at the first read" do
      load = %{state: :over, words: "server load at 1.62 of 1.5 per CPU thread (108% of budget)"}

      assert {%{"server cpu" => %{state: :ok}} = kept, [%{shown: shown}]} =
               put(%{"server load" => load}, [signal(line(40, 40), :cpu)])

      assert shown == %{}
      assert map_size(kept) == 1
    end

    test "Many: the words of the processors and of a container show their own budget" do
      processors = %{id: "server processors", kind: :cpu, samples: line(95, 95)}
      {kept, _events} = put(%{}, [processors])

      assert kept["server processors"].words ==
               "server processors at 95% of 90% (106% of budget)"

      container = %{id: "server container app memory", kind: :container, samples: line(80, 80)}
      {kept, _events} = put(%{}, [container])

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

      {kept, _events} = put(%{}, ci)

      assert Map.new(kept, fn {id, %{words: words}} -> {id, words} end) == %{
               "CI job a" => "CI job a at 4 min 30 s of 5 min (90% of budget)",
               "CI job b" => "CI job b at 30 s of 45 s (67% of budget)",
               "CI queue wait" => "CI queue wait at 6 min of 5 min (120% of budget)",
               "CI runner" => "a CI job waits 12 minutes and the runner runs nothing"
             }
    end

    test "Boundaries: a trend that crosses within the hour reads about 1 hour" do
      {kept, _events} = put(%{}, [signal(line(5, 84.9))])
      assert kept["server memory"].words =~ "reaches 85% in about 1 hour"
      refute kept["server memory"].words =~ "hours"
    end
  end
end
