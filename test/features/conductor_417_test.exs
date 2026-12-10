defmodule Conductor.Features.Conductor417Test do
  # dendral/conductor#417: the burn-down and the daily and weekly Measures start each day at midnight in the Owner's
  # time zone (`owner_time_zone` in config/config.exs), not at midnight UTC. Times stay UTC; only the day boundary
  # moves (`Conductor.Core.OwnerTime.today/1` and `start_of_day/1`).
  #
  # The first scenario runs as the burn-down scenario of conductor#182 does: a fresh StateKeeper gets a `Dependencies`
  # Fact, one Poller pass at a fixed time saves the row of the day, and the Owner opens /progress through the real
  # Endpoint. The Measure scenarios read the periods that `Conductor.Core.Measures.due/1` gives the PerformanceRecorder.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-417.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Core.Measures
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper

  @endpoint ConductorWeb.Endpoint
  @zone "America/New_York"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _board} = BoardActions.start_board()
    [conn: build_conn()]
  end

  # Scenario: An evening in the Owner's zone is still today

  defgiven ~r/^the Owner's zone is America\/New_York and the time is (?<at>\S+ \S+) UTC\z/,
           %{at: at},
           _ do
    assert Application.get_env(:conductor, :owner_time_zone) == @zone

    # A fresh StateKeeper: the day of its last count lives in its memory, and an earlier test may have counted a day.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    :ok =
      StateKeeper.update(%Dependencies{
        cards: %{"conductor#1" => %{title: "Card 1", blockers: []}},
        milestone: %{title: "Feature parity", open: 1, closed: 1}
      })

    {:ok, %{now: utc(at)}}
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn, now: now} do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    {:ok, view, _html} = live(conn, "/progress")
    {:ok, %{view: view}}
  end

  defthen ~r/^the burn-down's newest day is (?<day>\S+)\z/, %{day: day}, %{view: view} do
    assert has_element?(view, "#burn-down-#{day} [data-col=day]", day)
    {:ok, rows} = StateKeeper.burn_down()
    assert List.last(rows).day == Date.from_iso8601!(day)
    refute has_element?(view, "#burn-down-2026-12-10")
    :ok
  end

  # Scenario: A daily Measure covers the Owner's day

  defgiven ~r/^the time is (?<at>\S+ \S+) UTC\z/, %{at: at}, _ do
    {:ok, %{now: utc(at)}}
  end

  defwhen ~r/^Conductor counts the daily Measure that is due\z/, _, %{now: now} do
    [daily, _weekly] = Measures.due(now)
    {:ok, %{daily: daily}}
  end

  defthen ~r/^its period is (?<period>\S+), from (?<from>\S+ \S+) to (?<to>\S+ \S+) in America\/New_York\z/,
          %{period: period, from: from, to: to},
          %{daily: daily} do
    assert daily.period == period
    assert DateTime.compare(daily.from, owner(from)) == :eq
    assert DateTime.compare(daily.to, owner(to)) == :eq
    # The period stays a UTC time: only where it falls moves.
    assert daily.from.time_zone == "Etc/UTC"
    :ok
  end

  # Scenario: Summer time

  defgiven ~r/^a day in July in America\/New_York\z/, _, _ do
    {:ok, %{day: ~D[2026-07-15]}}
  end

  defwhen ~r/^Conductor counts that day\z/, _, %{day: day} do
    # The Clock Fact of the next morning counts the day before it.
    [daily, _weekly] = Measures.due(~U[2026-07-16 12:00:00Z])
    assert daily.period == Date.to_iso8601(day)
    {:ok, %{daily: daily}}
  end

  defthen ~r/^the day starts at 04:00 UTC, not 05:00\z/, _, %{daily: daily} do
    assert daily.from == ~U[2026-07-15 04:00:00Z]
    assert daily.to == ~U[2026-07-16 04:00:00Z]
    :ok
  end

  defp utc(text), do: DateTime.from_iso8601(text <> ":00Z") |> elem(1)

  defp owner(text) do
    [date, time] = String.split(text, " ")

    Date.from_iso8601!(date)
    |> DateTime.new!(Time.from_iso8601!(time <> ":00"), @zone)
    |> DateTime.shift_zone!("Etc/UTC")
  end
end
