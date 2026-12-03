defmodule Conductor.Runtime.PollerTest do
  @moduledoc "The Poller runs one job at an interval, one run at a time (lib/conductor/runtime/poller.ex)."

  use ExUnit.Case, async: true

  require Periodic.Test

  alias Conductor.Runtime.Poller

  @telemetry_id :poller_overlap_test

  test "a tick that comes while the last run still goes is skipped, not stacked" do
    test = self()
    name = {:global, {__MODULE__, make_ref()}}
    Periodic.Test.observe(@telemetry_id)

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

    Periodic.Test.tick(name)
    assert_receive {:running, job}

    # The run takes longer than the interval: the next tick starts no second run.
    Periodic.Test.tick(name)
    Periodic.Test.assert_periodic_event(@telemetry_id, :skipped, %{still_running: ^job})
    refute_received {:running, _job}

    send(job, :finish)
    Periodic.Test.assert_periodic_event(@telemetry_id, :finished, %{reason: :normal, job: ^job})
  end

  test "the first run starts at once, and the app's Poller runs every 10,000 ms" do
    test = self()

    start_supervised!(
      Poller.child_spec(run: fn -> send(test, :ran) end, every: 60_000, name: nil)
    )

    assert_receive :ran

    assert Application.fetch_env!(:conductor, Poller)[:every] == 10_000
  end

  test "the app starts the Poller only when config enables it" do
    run = fn -> :ok end
    assert Poller.children(run, enabled: false, every: 10_000) == []
    assert Poller.children(run, every: 10_000) == []

    assert [%{id: Poller, start: {Periodic, :start_link, [opts]}}] =
             Poller.children(run, enabled: true, every: 10_000)

    assert opts[:every] == 10_000
    assert opts[:on_overlap] == :ignore
    assert opts[:initial_delay] == 0
    assert opts[:run] == run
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

    test "a check that raises gives its message" do
      assert Poller.wait_until(fn -> raise "no page" end, every: 1, limit: 0) ==
               {:error, "no page"}
    end
  end
end
