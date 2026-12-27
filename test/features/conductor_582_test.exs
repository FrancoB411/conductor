defmodule Conductor.Features.Conductor582Test do
  # conductor#582: the Progress page draws today's six Performance measures as dashboard sparklines. It shows them in
  # the sections Speed and Reliability, and its head counts the Cards merged today. The look and the motion are items
  # 2 and 8 of the mockup that the Owner approved (test/visual/designs/progress-motion.html).
  #
  # The scenarios of the hours draw the real page (`ConductorWeb.ProgressLive.render/1`). They give it the hours that
  # the one Query of today would give, as `ConductorWeb.ProgressPages` does. A line that goes off goal and back needs
  # hours that a few merges cannot give. Each Then step reads the chart by its data attributes.
  #
  # The scenarios of the motion start Conductor on a free port (Conductor.MenuBrowser). The real Measures Sensor reads
  # 27 merges of today. Each scenario runs one test of test/visual/progress_motion.spec.mjs in a real browser. The step "merge" of the spec merges one more
  # Card on the test GitHost and runs the Measures Sensor again.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes, and the browser's LiveView processes and the
  # steps share the sandbox of the database.
  use Cabbage.Feature, async: false, file: "conductor-582.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.MenuBrowser
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StepServer
  alias ConductorWeb.ProgressRows

  @endpoint ConductorWeb.Endpoint

  # The browser steps build the assets and run Playwright. A tuple, not `timeout: ...`: Cabbage runs each module tag
  # as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(8)}

  # Mon 2026-12-07 in the Owner's time zone, America/New_York: today starts at midnight EST, 05:00 UTC.
  @midnight ~U[2026-12-07 05:00:00Z]

  # 3 PM EST: the time of the last Clock Fact when the page opens in the browser.
  @now ~U[2026-12-07 20:00:00Z]

  @spec_file "progress_motion.spec.mjs"
  @draw "the charts draw in from the left"
  @count "the merged-today count rolls up at a merge"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _card} = BoardActions.start_board()
    %{conn: build_conn()}
  end

  # Scenario: The tray shows two sections

  defgiven ~r/^the StateKeeper holds today's ten measures\z/, _, _ do
    for k <- 1..3, do: merged(k, at(9, 10 * k))
    MeasuresPass.run(at(10, 5))
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} = context do
    cond do
      # The browser scenarios open the page in the spec.
      Map.has_key?(context, :browser) ->
        :ok

      Map.has_key?(context, :hours) ->
        {:ok, %{doc: page(context.hours)}}

      true ->
        {:ok, view, _html} = live(conn, "/progress")
        _html = loaded(view)
        {:ok, %{view: view}}
    end
  end

  # conductor#611 adds "Page load (p90)" to the section Speed, and conductor#671 splits the lead time and the CI wait.
  defthen ~r/^the tray shows the section Speed with six measures and the section Reliability with four\z/,
          _,
          %{view: view} do
    assert has_element?(view, "#performance-speed h3", "Speed")
    assert has_element?(view, "#performance-reliability h3", "Reliability")

    for {section, names} <- [
          {"speed",
           ~w(cards_merged queue_wait build_to_merge ci_rounds ci_round_minutes page_load)},
          {"reliability",
           ~w(delays change_failure_rate owner_messages_per_card rule_breaks_per_100)}
        ] do
      doc = LazyHTML.from_fragment(render(element(view, "#performance-#{section}")))
      ids = doc |> LazyHTML.query("[data-measure]") |> LazyHTML.attribute("id")
      assert ids == Enum.map(names, &"measure-#{&1}")
    end

    :ok
  end

  # Scenario: Each chart shows the state of each hour

  defgiven ~r/^"Build to merge" is on goal from 12 AM to 1 PM, off goal from 1 PM to 3 PM, and on goal after\z/,
           _,
           _ do
    # The hours of 1 PM and 2 PM hold 3 h, over the goal of 2.5 h. The others hold 2 h.
    lead = fn hour -> if hour in [13, 14], do: 3 * 3600, else: 2 * 3600 end
    {:ok, %{hours: hours(17, %{"build_to_merge" => lead})}}
  end

  defwhen ~r/^the Owner opens the Progress page at 4 PM\z/, _, %{hours: hours} do
    {:ok, %{doc: page(hours)}}
  end

  defthen ~r/^the line of "Build to merge" is green to 1 PM, amber from 1 PM to 3 PM, and green after\z/,
          _,
          %{doc: doc} do
    assert runs(doc, "build_to_merge", "[data-run]") ==
             [{"success", 0, 13}, {"warning", 13, 15}, {"success", 15, 16}]

    :ok
  end

  defthen ~r/^a faint amber shade stands behind 1 PM to 3 PM, over the grey normal band\z/,
          _,
          %{doc: doc} do
    assert runs(doc, "build_to_merge", "[data-shade]") == [{"warning", 13, 15}]
    chart = LazyHTML.query(doc, "#measure-build_to_merge-chart")
    # The band comes first in the SVG, so the shade stands over it.
    assert [band, shades] = LazyHTML.query(chart, "[data-band], [data-shades]") |> Enum.to_list()
    assert LazyHTML.attribute(band, "data-band") == [""]
    assert LazyHTML.query(shades, "[data-shade]") |> Enum.count() == 1
    :ok
  end

  defthen ~r/^the axis shows 12 AM, 6 AM, 12 PM and "now"\z/, _, %{doc: doc} do
    labels =
      doc
      |> LazyHTML.query("#measure-build_to_merge-chart [data-axis] text")
      |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))

    assert labels == ["12 AM", "6 AM", "12 PM", "now"]
    :ok
  end

  defthen ~r/^the end dot has the color of the state of now\z/, _, %{doc: doc} do
    dot = LazyHTML.query(doc, "#measure-build_to_merge-chart [data-end]")
    assert LazyHTML.attribute(dot, "data-state") == ["success"]
    assert LazyHTML.attribute(dot, "cx") == ["100%"]

    # The page's policy (`default-src 'self'`) drops each inline style, so SVG attributes place the dot and the axis.
    assert doc |> LazyHTML.query("#performance [style], #performance style") |> Enum.empty?()
    :ok
  end

  # Scenario: An hour far off goal shows red

  defgiven ~r/^"Minutes per CI round" shows 11 min at 2 PM\z/, _, _ do
    ci = fn hour -> if hour == 14, do: 11.0, else: 5.0 end
    {:ok, %{hours: hours(17, %{"ci_round_minutes" => ci})}}
  end

  defthen ~r/^the line of "Minutes per CI round" is red at 2 PM\z/, _, %{doc: doc} do
    assert {"error", 14, 15} in runs(doc, "ci_round_minutes", "[data-run]")
    assert {"error", 14, 15} in runs(doc, "ci_round_minutes", "[data-shade]")
    :ok
  end

  # Scenario: The charts draw in from the left

  defgiven ~r/^the StateKeeper holds today's hourly points\z/, _, _ do
    {:ok, %{browser: browser()}}
  end

  defthen ~r/^one clip edge shows each line and its hour ticks from left to right, in 900 ms\z/,
          _,
          %{browser: browser} do
    run_spec(browser, [@draw], "progress-motion")
  end

  defthen ~r/^no part of the right side shows before the edge\z/, _, _ do
    # The spec of the step above checks that each line and tick sits under the clip edge.
    :ok
  end

  defthen ~r/^the band, the shades and the labels fade in\z/, _, _ do
    # The spec of the first Then step checks each fade.
    :ok
  end

  # Scenario: The merged-today count rolls up at a merge

  defgiven ~r/^the top of the Progress page shows "Merged today 27"\z/, _, %{conn: conn} do
    browser = browser()
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#merged-today", "27")
    {:ok, %{browser: browser}}
  end

  defwhen ~r/^Gitea merges a Card's pull request, and the Measures Sensor reads it\z/, _, _ do
    # The spec runs the step "merge".
    :ok
  end

  defthen ~r/^the count rolls up to 28, digit by digit\z/, _, %{browser: browser} do
    run_spec(browser, [@count], "progress-motion")
  end

  defthen ~r/^the count equals the sum of the hours of "Cards merged per hour"\z/, _, %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#merged-today", "28")
    assert has_element?(view, "#measure-cards_merged-note", "28 in 24 h")
    :ok
  end

  # Scenario: Reduced motion draws the charts at once

  defgiven ~r/^the browser asks for reduced motion\z/, _, _ do
    {:ok, %{browser: browser()}}
  end

  # One world for both tests in turn: the page loads, then one more Card merges.
  defthen ~r/^each chart shows whole at once, and the count changes with no roll\z/,
          _,
          %{browser: browser} do
    run_spec(browser, [@draw, @count], "progress-motion-reduced")
    :ok
  end

  # The browser world: 27 Cards merged today from 12:10 AM, one each 30 minutes, which the Measures Sensor read at 3 PM.
  # Conductor serves the page, and the step server merges one more Card.
  defp browser do
    for k <- 1..27, do: merged(k, DateTime.add(@midnight, 600 + (k - 1) * 1800))
    MeasuresPass.run(@now)
    %{url: MenuBrowser.serve(), env: [{"STEP_URL", StepServer.serve(%{"merge" => &merge/0})}]}
  end

  # Gitea merges a 28th Card at 2:58 PM, and the Measures Sensor reads it a minute after 3 PM. The StateKeeper
  # publishes the `MeasuresChanged` Event of the new today Fact, so the page loads its snapshot again.
  defp merge do
    merged(28, DateTime.add(@now, -120))
    MeasuresPass.run(DateTime.add(@now, 60))
  end

  # Runs each test of `tests` of the spec in the browser project `project`, in turn, against the one world of `browser`.
  defp run_spec(browser, tests, project) do
    MenuBrowser.run(@spec_file, browser.url, tests, [project], browser.env)
  end

  # Gitea merged the pull request of the Card `k` at `merged_at`, and master's statuses on its merge commit are green.
  defp merged(k, merged_at),
    do: Fake.put_merge("conductor##{500 + k}", merged_at, "merge-of-#{k}", "success")

  defp at(hour, minute), do: DateTime.add(@midnight, hour * 3600 + minute * 60)

  # `count` hours of today from midnight, as the Query of today gives them. Each measure is on goal, except each
  # measure of `by`. The function of such a measure gives its value of each hour.
  defp hours(count, by) do
    for hour <- 0..(count - 1) do
      measures =
        for {name, goal, target, value} <- [
              {"cards_merged", "Speed", 2, 3.0},
              {"queue_wait", "Speed", 3600, 600},
              {"build_to_merge", "Speed", 9000, 2 * 3600},
              {"ci_rounds", "Speed", 3, 2.0},
              {"ci_round_minutes", "Speed", 7, 5.0},
              {"delays", "Reliability", 0, 0},
              {"change_failure_rate", "Reliability", 0.15, 0.05},
              {"owner_messages_per_card", "Reliability", 1, 0.5},
              {"rule_breaks_per_100", "Reliability", 2, 1.0}
            ],
            do: %{
              name: name,
              goal: goal,
              target: target,
              value: if(by[name], do: by[name].(hour), else: value)
            }

      %{at: at(hour, 0), hour: hour, measures: measures}
    end
  end

  # The page as the LiveView draws it from `hours`, as a document.
  defp page(hours) do
    read = %{
      now: at(length(hours) - 1, 5),
      lanes: [],
      owner: [],
      tech_lead: [],
      roadmap: %{
        read?: true,
        titles: %{},
        ready: [],
        one: [],
        more: [],
        cards: %{},
        draft: {"Draft", :not_running}
      },
      today: %{period: "last-24-hours", hours: hours},
      days: [],
      capacity: nil
    }

    %{
      flash: %{},
      data: ProgressRows.of(read),
      error: false,
      top: nil,
      loaded: true,
      menu_open: false,
      __changed__: nil
    }
    |> ConductorWeb.ProgressLive.render()
    |> rendered_to_string()
    |> LazyHTML.from_fragment()
  end

  # Each run of the chart of `name` that `selector` finds: its state and its first and last hour.
  defp runs(doc, name, selector) do
    for run <- LazyHTML.query(doc, "#measure-#{name}-chart #{selector}") do
      [state] = LazyHTML.attribute(run, "data-state")
      [from] = LazyHTML.attribute(run, "data-from")
      [to] = LazyHTML.attribute(run, "data-to")
      {state, String.to_integer(from), String.to_integer(to)}
    end
  end
end
