defmodule Conductor.Runtime.PollerTest do
  @moduledoc "The Poller runs one job at an interval, one run at a time (lib/conductor/runtime/poller.ex)."

  use ExUnit.Case, async: true

  require Periodic.Test

  alias Conductor.Runtime.Poller
  alias Periodic.Test

  @telemetry_id :poller_overlap_test

  test "a tick that comes while the last run still goes is skipped, not stacked" do
    test = self()
    name = {:global, {__MODULE__, make_ref()}}
    Test.observe(@telemetry_id)

    run = fn ->
      send(test, {:running, self()})
      receive do: (:finish -> :ok)
    end

    start_supervised!(
      Poller.child_spec(
        run: run,
        every: 10_000,
        name: name,
        telemetry_id: @telemetry_id,
        mode: :manual
      )
    )

    Test.tick(name)
    assert_receive {:running, job}

    # The run takes longer than the interval: the next tick starts no second run.
    Test.tick(name)
    Test.assert_periodic_event(@telemetry_id, :skipped, %{still_running: ^job})
    refute_received {:running, _job}

    send(job, :finish)
    Test.assert_periodic_event(@telemetry_id, :finished, %{reason: :normal, job: ^job})
  end

  test "the first run starts at once, and the app's Pollers of the pull Sensors run every 10,000 ms" do
    test = self()

    start_supervised!(
      Poller.child_spec(run: fn -> send(test, :ran) end, every: 60_000, name: nil)
    )

    assert_receive :ran

    assert Application.fetch_env!(:conductor, Poller)[:every] == 10_000
  end

  test "a run that passes its time limit is stopped, and the Poller ends it with :timeout" do
    name = {:global, {__MODULE__, make_ref()}}

    start_supervised!(
      Poller.child_spec(
        run: fn -> receive do: (:never -> :ok) end,
        every: 10_000,
        timeout: 10,
        name: name,
        mode: :manual
      )
    )

    assert Test.sync_tick(name) == {:ok, :timeout}
  end

  # conductor#722: with `retry`, the Poller ticks every `retry` and skips the ticks of the pause after a good run.
  describe "a Poller with retry" do
    @describetag :capture_log

    # A Poller that runs every 3 ticks; each run takes its end from `ends`, then each later run ends well.
    defp retrying(ends, opts \\ []) do
      name = {:global, {__MODULE__, make_ref()}}
      ends = start_supervised!({Agent, fn -> ends end})

      run = fn ->
        case Agent.get_and_update(ends, &{List.first(&1, :ok), Enum.drop(&1, 1)}) do
          :ok -> :ok
          :hang -> receive do: (:never -> :ok)
          reason -> exit(reason)
        end
      end

      opts =
        Keyword.merge([run: run, every: 30_000, retry: 10_000, name: name, mode: :manual], opts)

      {name, Poller.child_spec(opts)}
    end

    test "after a run that succeeds it skips the ticks up to `every`" do
      {name, spec} = retrying([])
      assert %{start: {Periodic, :start_link, [opts]}} = spec
      assert opts[:every] == 10_000
      start_supervised!(spec)

      for _run <- 1..2 do
        assert Test.sync_tick(name) == {:ok, :normal}
        for _skip <- 1..2, do: assert(Test.sync_tick(name) == {:error, :job_not_started})
      end
    end

    test "after each run that fails or passes its time limit, the next tick runs again" do
      {name, spec} = retrying([{:shutdown, :down}, :hang, :boom], timeout: 1_000)
      start_supervised!(spec)

      assert Test.sync_tick(name) == {:ok, {:shutdown, :down}}
      assert Test.sync_tick(name) == {:ok, :timeout}
      assert Test.sync_tick(name) == {:ok, :boom}
      assert Test.sync_tick(name) == {:ok, :normal}
      assert Test.sync_tick(name) == {:error, :job_not_started}
    end

    test "a Poller that starts again runs at its first tick, also in the pause of the last one" do
      {name, spec} = retrying([])
      start_supervised!(spec)
      assert Test.sync_tick(name) == {:ok, :normal}
      :ok = stop_supervised(spec.id)
      start_supervised!(spec)
      assert Test.sync_tick(name) == {:ok, :normal}
    end
  end

  describe "the shared wait" do
    doctest Poller, only: [wait_until: 2]

    # A check that fails `fails` times, then passes; it counts its tries in an Agent of the test.
    defp check_after(fails) do
      tries = start_supervised!({Agent, fn -> 0 end})

      check = fn ->
        n = Agent.get_and_update(tries, &{&1 + 1, &1 + 1})
        if n > fails, do: :ok, else: {:error, "try #{n} failed"}
      end

      {check, fn -> Agent.get(tries, & &1) end}
    end

    test "the wait ends when the check holds, and leaves no message" do
      {check, tries} = check_after(2)
      assert Poller.wait_until(check, every: 1, limit: 5_000) == :ok
      assert tries.() == 3
      refute_received _any
    end

    test "the wait ends at its limit with the reason of the last try" do
      assert {:error, "try " <> n} =
               Poller.wait_until(elem(check_after(1_000_000), 0), every: 1, limit: 50)

      assert String.to_integer(String.trim_trailing(n, " failed")) > 1
      refute_received _any
    end

    test "with no time left the check runs once and gives its own reason" do
      {check, tries} = check_after(5)
      assert Poller.wait_until(check, every: 1, limit: 0) == {:error, "try 1 failed"}
      assert tries.() == 1
    end
  end
end
