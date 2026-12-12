defmodule ConductorWeb.ControlsLiveTest do
  @moduledoc """
  The Controls page, `/controls` (conductor#203): it shows the Settings of the Engineer limit read only, in each of its
  states (the start values, saved values, and a StateKeeper that does not answer), and reads them again at each Event
  of the Build queue and of a move of the limit.
  """

  # Not async: the StateKeeper is a named process.
  use ConductorWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo

  test "before the first save, the page shows the start values and no count yet", %{conn: conn} do
    # A new StateKeeper has counted no Engineers yet.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    {:ok, view, _html} = live(conn, "/controls")

    assert has_element?(view, "#start-values")
    assert has_element?(view, "#engineer-limit", "6")
    assert has_element?(view, "#engineer-max", "6")
    assert has_element?(view, "#rate-low", "10")
    assert has_element?(view, "#rate-high", "25")
    assert has_element?(view, "#engineer-schedulers", "4")
    assert has_element?(view, "#heavy-runs", "3")
    assert has_element?(view, "#engineers-running", "–")
    assert has_element?(view, "#rate-now", "–")
    assert has_element?(view, "#failure-rate", "not measured")
    assert has_element?(view, "#how-to-save", "set_setting")
    refute has_element?(view, "#limit-change")
  end

  test "after a save, the page shows the saved values, the queue and the rate of the newest week",
       %{conn: conn} do
    {:ok, _settings} =
      StateKeeper.save_settings(%{
        "max_running_cards" => 2,
        "rate_up_below" => 5,
        "schedulers_per_engineer" => 3,
        "heavy_runs_at_once" => 2
      })

    week(0.12)

    {:ok, view, _html} = live(conn, "/controls")
    refute has_element?(view, "#start-values")
    assert has_element?(view, "#engineer-limit", "2")
    assert has_element?(view, "#engineer-schedulers", "3")
    assert has_element?(view, "#heavy-runs", "2")
    assert has_element?(view, "#rate-now", "12%")
    assert has_element?(view, "#failure-rate", "between the thresholds")

    send(view.pid, {:event, %BuildQueue{waiting: ["c#2", "c#3"], running: 2, limit: 2}})
    assert has_element?(view, "#engineers-running", "2")
    assert has_element?(view, "#engineers", "2 Cards wait")
  end

  test "the page names a rate over the high threshold and under the low one", %{conn: conn} do
    week(0.4)
    {:ok, view, _html} = live(conn, "/controls")
    assert has_element?(view, "#failure-rate", "over the high threshold")

    {:ok, _settings} =
      StateKeeper.save_settings(%{"rate_up_below" => 50, "rate_down_above" => 60})

    send(view.pid, {:event, %LimitChanged{from: 3, to: 4, period: "2026-W49", text: "Raised."}})
    assert has_element?(view, "#failure-rate", "under the low threshold")
  end

  test "a move of the limit shows its sentence at the next Event, and other Events change nothing",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, "/controls")
    refute has_element?(view, "#limit-change")

    {:ok, _settings} = StateKeeper.save_settings(%{"max_running_cards" => 1})

    send(
      view.pid,
      {:event, %StopChanged{card: "c#1", stop: 1, change: :shown}}
    )

    assert has_element?(view, "#engineer-limit", "6")

    Repo.insert!(%Conductor.Runtime.Storage.Setting{name: "limit_change", value: "Lowered: 40%."})

    send(
      view.pid,
      {:event, %LimitChanged{from: 3, to: 2, period: "2026-W49", text: "Lowered: 40%."}}
    )

    assert has_element?(view, "#limit-change", "Lowered: 40%.")
    assert has_element?(view, "#engineer-limit", "1")
  end

  test "when the StateKeeper cannot read the Settings, the page says so", %{conn: conn} do
    # The sandbox rolls the drop back when the test ends.
    Repo.query!("DROP TABLE settings")

    ExUnit.CaptureLog.capture_log(fn ->
      {:ok, view, _html} = live(conn, "/controls")
      assert has_element?(view, "[role=alert]", "could not read the Settings")
      refute has_element?(view, "#engineers")

      send(view.pid, {:event, %BuildQueue{waiting: [], running: 1, limit: 3}})
      assert has_element?(view, "[role=alert]", "could not read the Settings")
    end)
  end

  # The measures of the week 2026-W49, as the StateKeeper saves them (conductor#94): the lead time first, then the
  # change failure rate.
  defp week(rate) do
    for {name, value} <- [{"lead_time", "not measured"}, {"change_failure_rate", rate}] do
      Repo.insert!(%Measure{
        period: "2026-W49",
        from: ~U[2026-11-30 00:00:00Z],
        name: name,
        value: %{"v" => value},
        goal: "Reliability",
        saved_at: ~U[2026-12-07 01:00:00Z]
      })
    end
  end
end
