defmodule ConductorWeb.ControlsLiveTest do
  @moduledoc """
  The Controls page, `/controls` (conductor#203): it shows the Settings of the Engineer limit read only, in each of its
  states (the start values, saved values, and a StateKeeper that does not answer), and reads them again at each Event
  of the Build queue and of a move of the limit.

  The page reads through the controls Query of the API and gets each Event from the EventBus (conductor#535;
  guides/architecture/boundary.md, rule 7). So each Event here goes through the EventBus: the StateKeeper publishes the
  `BuildQueue` Event at a real pass, and the test publishes the other Events with `EventBus.publish/1`. A test never
  sends an Event to the page by hand, so a page that listens past the EventBus fails it.

  It keeps the rule "A Display loads its snapshot in the background, one load at a time" (conductor#603;
  guides/architecture/ui-and-operations.md, section 2) for the Controls page.
  """

  # Not async: the StateKeeper is a named process.
  use ConductorWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads

  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Inputs.API.Queries.Controls
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo

  # The rule of guides/architecture/ui-and-operations.md, section 2 (conductor#603): a Display loads its snapshot in
  # the background, one load at a time. A suspended StateKeeper holds the first read, so each Event of the burst comes
  # during it.
  test "a burst of 50 Events during a read starts one more read, and no other", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)

    count_calls({Controls, :run, 1})
    on_exit(fn -> if pid = Process.whereis(StateKeeper), do: :sys.resume(pid) end)
    :ok = :sys.suspend(StateKeeper)

    for _n <- 1..50,
        do:
          :ok =
            EventBus.publish(%LimitChanged{from: 3, to: 4, period: "2026-W49", text: "Raised."})

    # The page's process reads nothing itself, so it answers while the read waits.
    assert render(view) =~ "engineers"
    assert_receive {:trace, _pid, :call, {Controls, :run, _args}}, 1_000
    assert started({Controls, :run, 1}) == 0

    :ok = :sys.resume(StateKeeper)
    _html = loaded(view)
    assert started({Controls, :run, 1}) == 1
    assert has_element?(view, "#engineer-limit")
  end

  test "an Event of the Controls page reads only in the background" do
    assert [%{background?: true, reads: []}] =
             event_clauses("lib/conductor_web/live/controls_live.ex")
  end

  test "before the first save, the page shows the start values and no count yet", %{conn: conn} do
    # A new StateKeeper has counted no Engineers yet.
    new_state_keeper()

    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)

    assert has_element?(view, "#start-values")
    assert has_element?(view, "#engineer-limit", "6")
    assert has_element?(view, "#engineer-max", "6")
    assert has_element?(view, "#rate-low", "10")
    assert has_element?(view, "#rate-high", "25")
    assert has_element?(view, "#engineers-running", "–")
    assert has_element?(view, "#rate-now", "–")
    assert has_element?(view, "#failure-rate", "not measured")
    assert has_element?(view, "#how-to-save", "set_setting")
    refute has_element?(view, "#limit-change")
  end

  test "after a save, the page shows the saved values, the queue and the rate of the newest week",
       %{conn: conn} do
    # An earlier test can leave Cards in Build in the StateKeeper, which would wait in the queue of this one.
    new_state_keeper()

    {:ok, _settings} =
      StateKeeper.save_settings(%{"max_running_cards" => 2, "rate_up_below" => 5})

    week(0.12)

    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    refute has_element?(view, "#start-values")
    assert has_element?(view, "#engineer-limit", "2")
    assert has_element?(view, "#rate-now", "12%")
    assert has_element?(view, "#failure-rate", "between the thresholds")

    # A pass with two kept starts: the StateKeeper publishes the BuildQueue Event of two running Engineers.
    start_engineers(2)
    :ok = StateKeeper.update(%Engineers{engineers: []})
    _html = loaded(view)
    assert has_element?(view, "#engineers-running", "2")
    assert has_element?(view, "#engineers", "0 Cards wait")
  end

  test "the page names a rate over the high threshold and under the low one", %{conn: conn} do
    week(0.4)
    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    assert has_element?(view, "#failure-rate", "over the high threshold")

    {:ok, _settings} =
      StateKeeper.save_settings(%{"rate_up_below" => 50, "rate_down_above" => 60})

    :ok = EventBus.publish(%LimitChanged{from: 3, to: 4, period: "2026-W49", text: "Raised."})
    _html = loaded(view)
    assert has_element?(view, "#failure-rate", "under the low threshold")
  end

  test "a move of the limit shows its sentence and the new limit at its Event", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    refute has_element?(view, "#limit-change")

    {:ok, _settings} = StateKeeper.save_settings(%{"max_running_cards" => 1})
    Repo.insert!(%Conductor.Runtime.Storage.Setting{name: "limit_change", value: "Lowered: 40%."})
    assert has_element?(view, "#engineer-limit", "6")

    :ok =
      EventBus.publish(%LimitChanged{from: 3, to: 2, period: "2026-W49", text: "Lowered: 40%."})

    _html = loaded(view)

    assert has_element?(view, "#limit-change", "Lowered: 40%.")
    assert has_element?(view, "#engineer-limit", "1")
  end

  test "when the StateKeeper cannot read the Settings, the page says so", %{conn: conn} do
    # The sandbox rolls the drop back when the test ends.
    Repo.query!("DROP TABLE settings")

    ExUnit.CaptureLog.capture_log(fn ->
      {:ok, view, _html} = live(conn, "/controls")
      _html = loaded(view)
      assert has_element?(view, "[role=alert]", "could not read the Settings")
      refute has_element?(view, "#engineers")

      :ok = EventBus.publish(%BuildQueue{waiting: [], running: 1, limit: 3})
      _html = loaded(view)
      assert has_element?(view, "[role=alert]", "could not read the Settings")
    end)
  end

  test "when the StateKeeper does not answer, the page says so", %{conn: conn} do
    # The StateKeeper is gone; the next test gets it back, whether this one passes or not.
    on_exit(fn -> Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper) end)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    assert has_element?(view, "[role=alert]", "could not read the Settings")
    refute has_element?(view, "#engineers")
  end

  # A new StateKeeper, with no Card and no count of the Engineers.
  defp new_state_keeper do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
  end

  # `count` starts that wait in ObanUniqueJob, each of its own Card: the StateKeeper counts each as a running Engineer.
  defp start_engineers(count) do
    for _n <- 1..count do
      card = "conductor##{System.unique_integer([:positive])}"

      :ok =
        ObanUniqueJob.enqueue(
          %{command: :start_engineer, card: card, fingerprint: "#{card}:start_engineer"},
          "A test enqueues it."
        )
    end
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
