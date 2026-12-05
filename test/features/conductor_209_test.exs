defmodule Conductor.Features.Conductor209Test do
  # dendral/conductor#209: the build fails on each break of a rule that the guides say a check keeps. Each scenario
  # gives one break to its check as a fixture, and the check must fail and name the break. The checks run on this
  # clone in test/architecture/ and in Credo (.credo.exs), so `mix precommit` and CI both run them.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-209.feature"

  import Credo.Test.Case, only: [to_source_file: 2, run_check: 2]

  alias Conductor.Check.NoNowOption
  alias Conductor.Check.OnlyClockUpdatesTime
  alias Conductor.GapScan.Timers
  alias Conductor.MarkerPosts
  alias Conductor.TransitionParity

  defmodule FixtureTransition do
    @moduledoc "A Transition of the test that names a Check with no module."
    def from, do: :build

    def checks,
      do: [Conductor.Core.Lifecycle.Checks.CIGreen, Conductor.Core.Lifecycle.Checks.NoSuchCheck]
  end

  # Scenario: A Transition names a Check with no module

  defgiven ~r/^a Transition module that lists a Check with no module\z/, _, _ do
    {:ok, %{transitions: [FixtureTransition | TransitionParity.transitions()]}}
  end

  defwhen ~r/^CI runs\z/, _, state do
    {:ok, %{result: run(state)}}
  end

  defthen ~r/^the parity test fails and names the Transition and the Check\z/, _, %{
    result: result
  } do
    assert {:error, message} = result
    assert message =~ "FixtureTransition names Conductor.Core.Lifecycle.Checks.NoSuchCheck"
    refute message =~ "names Conductor.Core.Lifecycle.Checks.CIGreen"
  end

  # Scenario: A module sets the time outside the Clock

  defgiven ~r/^a module other than the Clock Sensor that calls StateKeeper.update_time\/1\z/,
           _,
           _ do
    source = """
    defmodule Conductor.Inputs.Sensors.Board do
      alias Conductor.Runtime.StateKeeper

      def read, do: StateKeeper.update_time(~U[2026-12-05 12:00:00Z])
    end
    """

    {:ok,
     %{source: source, path: "lib/conductor/inputs/sensors/board.ex", check: OnlyClockUpdatesTime}}
  end

  defwhen ~r/^Credo runs\z/, _, %{source: source, path: path, check: check} do
    {:ok, %{issues: source |> to_source_file(path) |> run_check(check)}}
  end

  defthen ~r/^OnlyClockUpdatesTime fails and names the module and the line\z/, _, %{
    issues: issues
  } do
    assert [issue] = issues
    assert issue.check == OnlyClockUpdatesTime
    assert issue.line_no == 4
    assert issue.message =~ "Conductor.Inputs.Sensors.Board"
  end

  # Scenario: A function takes a :now option

  defgiven ~r/^a module that passes the time to a function as a :now option\z/, _, _ do
    source = """
    defmodule Conductor.Core.Stops do
      def open?(stop, opts), do: stop.until > Keyword.fetch!(opts, :now)
      def due(stop, at), do: open?(stop, now: at)
    end
    """

    {:ok, %{source: source, path: "lib/conductor/core/stops.ex", check: NoNowOption}}
  end

  defthen ~r/^NoNowOption fails and names the module and the line\z/, _, %{issues: issues} do
    assert Enum.map(issues, & &1.line_no) |> Enum.sort() == [2, 3]
    assert Enum.all?(issues, &(&1.check == NoNowOption and &1.message =~ "Conductor.Core.Stops"))
  end

  # Scenario: A module outside the Commands posts a marker comment

  defgiven ~r/^a module that is not a Command and calls GitHost.add_comment\/2\z/, _, _ do
    source = """
    defmodule Conductor.Core.Approval do
      alias Conductor.Adapters.GitHost

      def approve(card), do: GitHost.add_comment(card, "<!-- approved -->")
    end
    """

    {:ok,
     %{
       sources: [{"lib/conductor/core/approval.ex", source} | MarkerPosts.lib_sources()],
       scan: MarkerPosts
     }}
  end

  defthen ~r/^the marker posts test fails and names the module and the line\z/, _, %{
    result: result
  } do
    assert {:error, message} = result
    assert message =~ "lib/conductor/core/approval.ex:4: Conductor.Core.Approval calls"
    refute message =~ "Conductor.Commands."
  end

  # Scenario: A new timer with no entry fails the build

  defgiven ~r/^a module that adds Process.send_after with no entry in the timer scan\z/, _, _ do
    source = """
    defmodule Conductor.Runtime.Reminder do
      def init(card) do
        Process.send_after(self(), {:remind, card}, 60_000)
        {:ok, card}
      end
    end
    """

    {:ok,
     %{
       sources: [{"lib/conductor/runtime/reminder.ex", source} | Timers.lib_sources()],
       scan: Timers
     }}
  end

  defthen ~r/^the timer scan fails and names the module, the function and the line\z/, _, %{
    result: result
  } do
    assert {:error, message} = result

    assert message =~
             "lib/conductor/runtime/reminder.ex:3: Conductor.Runtime.Reminder, init/1: Process.send_after with " <>
               "{:remind, card}"

    refute message =~ "Conductor.Runtime.Poller"
  end

  defp run(%{transitions: transitions}), do: TransitionParity.check(transitions)
  defp run(%{sources: sources, scan: scan}), do: scan.check(sources)
end
