defmodule Conductor.Features.Conductor645Test do
  # conductor#645: each chart of the Performance tray has an info icon. Its pop-up says what the chart counts, where
  # now stands against the goal, the far line and the normal range, what red usually means, the weak data of today,
  # and which chart to read next. The look is the design that the Owner approved, "Progress chart info pop-up".
  #
  # The scenarios of the content draw the real page (`ConductorWeb.ProgressLive.render/1`) from the hours that the one
  # Query of today would give, as test/features/conductor_582_test.exs does. A click on the icon opens the pop-up in the
  # browser only (the HTML `popover` of the icon), so these scenarios read the pop-up that the icon names.
  #
  # The browser scenarios save the same page next to the story pages (`ConductorWeb.ProgressPages.save_page/2`), and
  # run one test of test/visual/measure_info.spec.mjs in the pinned browser at 1440 or 390 px.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the browser scenarios write one shared folder of saved pages.
  use Cabbage.Feature, async: false, file: "conductor-645.feature"

  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Conductor.BrowserAssets
  alias Conductor.Core.CapacityCharts
  alias ConductorWeb.ProgressPages
  alias ConductorWeb.ProgressRows

  # The browser steps build the stylesheet and run Playwright. A tuple, not `timeout: ...`: Cabbage runs each module
  # tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  @visual Path.expand("../visual", __DIR__)
  @spec_file "measure_info.spec.mjs"
  @page "progress-645.html"

  # Mon 2026-12-07 in the Owner's time zone, America/New_York: today starts at midnight EST, 05:00 UTC.
  @midnight ~U[2026-12-07 05:00:00Z]

  # The values of the Owner's tray on 2026-12-20, as the approved design shows them, in the units of each measure. Since
  # conductor#671 the lead time of 6.3 h and the CI wait of 2.5 h are split into their parts.
  @now %{
    "cards_merged" => 1.0,
    "queue_wait" => 1.5 * 3600,
    "build_to_merge" => 4.8 * 3600,
    "ci_rounds" => 5.1,
    "ci_round_minutes" => 20.0,
    "page_load" => 0.1,
    "delays" => 1,
    "change_failure_rate" => 0.0,
    "owner_messages_per_card" => 2.7,
    "rule_breaks_per_100" => 8.5
  }

  # Scenario: The Owner opens the info of a chart

  defgiven ~r/^the Progress page shows "Minutes per CI round" at 20 min\z/, _, _ do
    doc = page()
    assert text(doc, "#measure-ci_round_minutes-value") =~ ~r/20\s*min/
    {:ok, %{doc: doc}}
  end

  # The icon opens the pop-up that it names: the browser shows it at a click.
  defwhen ~r/^the Owner clicks the info icon of that chart\z/, _, %{doc: doc} do
    {:ok, %{info: opened(doc, "ci_round_minutes")}}
  end

  defthen ~r/^a pop-up names what the chart counts, the goal 7 min and the normal range 2 to 6 minutes\z/,
          _,
          %{info: info} do
    assert text(info, "[data-info-counts]") =~ "The minutes that a Card waits on one CI run"
    assert text(info, "[data-info-goal]") == "goal 7 min"
    assert text(info, "[data-info-band]") =~ "2 to 6 min"
    :ok
  end

  defthen ~r/^it marks the current value 20 min as off the scale, in red\z/, _, %{info: info} do
    assert text(info, "[data-info-now]") == "now 20 min (off the scale)"
    assert attribute(info, "[data-info-now]", "data-state") == "error"

    # The triangle of now is red, and the bar pins it at its end.
    assert attribute(info, "[data-info-marker]", "data-state") == "error"
    assert attribute(info, "[data-info-marker]", "x") == "100%"
    :ok
  end

  # Scenario: A chart near the bottom of the window opens upward

  defgiven ~r/^the chart "Owner messages per Card" sits at the bottom of the window\z/, _, _ do
    {:ok, %{saved: save()}}
  end

  defwhen ~r/^the Owner clicks its info icon\z/, _, _ do
    :ok
  end

  defthen ~r/^the pop-up opens above the icon, and no part of it is outside the window\z/,
          _,
          %{saved: file} do
    run(file, "a chart near the bottom opens upward", "measure-info-1440")
  end

  # Scenario: A click outside closes the pop-up

  defgiven ~r/^the info pop-up of "Build to merge" is open\z/, _, _ do
    {:ok, %{saved: save()}}
  end

  defwhen ~r/^the Owner clicks anywhere outside it\z/, _, _ do
    :ok
  end

  defthen ~r/^the pop-up closes\z/, _, %{saved: file} do
    run(file, "a click outside closes the pop-up", "measure-info-1440")
  end

  # Scenario: A chart with weak data warns the Owner

  defgiven ~r/^the chart "Change failure rate" has a caveat\z/, _, _ do
    {:ok, %{doc: page()}}
  end

  defwhen ~r/^the Owner opens its info\z/, _, %{doc: doc} do
    {:ok, %{info: opened(doc, "change_failure_rate")}}
  end

  defthen ~r/^a yellow box says that a merge of today can still fail, because the nightly run tests master once a day\z/,
          _,
          %{info: info} do
    caveat = LazyHTML.query(info, "[data-info-caveat]")
    assert Enum.count(caveat) == 1
    assert LazyHTML.attribute(caveat, "data-state") == ["warning"]
    assert text(info, "[data-info-caveat]") =~ "The nightly run tests master once a day"
    assert text(info, "[data-info-caveat]") =~ "a merge of today can still fail tonight"
    :ok
  end

  # Scenario: The phone shows a drawer that fits its content

  defgiven ~r/^a screen 390 px wide\z/, _, _ do
    {:ok, %{saved: save()}}
  end

  defwhen ~r/^the Owner taps the info icon of "Page load \(p90\)"\z/, _, _ do
    :ok
  end

  defthen ~r/^a drawer opens from the bottom, no taller than its content\z/, _, %{saved: file} do
    run(file, "the phone shows a drawer that fits its content", "measure-info-390")
  end

  defthen ~r/^a tap outside it closes it\z/, _, %{saved: file} do
    run(file, "a tap outside closes the drawer", "measure-info-390")
  end

  # The pop-up that the info icon of `name` opens: the icon names it in `popovertarget`.
  defp opened(doc, name) do
    [target] =
      doc
      |> LazyHTML.query("#measure-#{name} [data-info-icon]")
      |> LazyHTML.attribute("popovertarget")

    info = LazyHTML.query(doc, "#" <> target)
    assert LazyHTML.attribute(info, "popover") == ["auto"]
    info
  end

  defp text(doc, selector), do: doc |> LazyHTML.query(selector) |> LazyHTML.text() |> squish()

  defp squish(text), do: text |> String.split() |> Enum.join(" ")

  defp attribute(doc, selector, name) do
    [value] = doc |> LazyHTML.query(selector) |> LazyHTML.attribute(name)
    value
  end

  # Saves the page with the app's stylesheet, for the browser.
  defp save do
    BrowserAssets.stylesheet()
    ProgressPages.save_page(@page, rendered())
  end

  # Runs the test named `test` of the spec in `project`, on the saved page `file`.
  defp run(file, test, project) do
    {output, status} =
      System.cmd("npx", ["playwright", "test", "--grep", test, "--project=#{project}"],
        cd: @visual,
        env: [{"MEASURE_INFO_PAGE", file}],
        stderr_to_stdout: true
      )

    assert status == 0, output

    assert output =~
             ~r/✓\s+\d+\s+\[#{project}\] › #{Regex.escape(@spec_file)}:\d+:\d+ › #{test} \(/u,
           output

    :ok
  end

  defp page, do: rendered() |> LazyHTML.from_fragment()

  # The page as the LiveView draws it from 16 hours of today, each with the values of `@now`.
  defp rendered do
    hours =
      for hour <- 0..15 do
        measures =
          for {name, goal, target} <- [
                {"cards_merged", "Speed", 2},
                {"queue_wait", "Speed", 3600},
                {"build_to_merge", "Speed", 9000},
                {"ci_rounds", "Speed", 3},
                {"ci_round_minutes", "Speed", 7},
                {"page_load", "Speed", 2},
                {"delays", "Reliability", 0},
                {"change_failure_rate", "Reliability", 0.15},
                {"owner_messages_per_card", "Reliability", 1},
                {"rule_breaks_per_100", "Reliability", 2}
              ],
              do: %{name: name, goal: goal, target: target, value: @now[name]}

        %{at: DateTime.add(@midnight, hour * 3600), hour: hour, measures: measures}
      end

    read = %{
      now: DateTime.add(@midnight, 15 * 3600 + 300),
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
      # No sample yet: a tile that loads would pulse, and the browser waits for each motion to end.
      capacity: CapacityCharts.of(%{now: @midnight, ci: [], series: %{}}, "workstation")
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
  end
end
