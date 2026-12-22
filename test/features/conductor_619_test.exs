defmodule Conductor.Features.Conductor619Test do
  # dendral/conductor#619: the Progress tray charts each of the Performance measures over the last 24 hours, not
  # over the hours since the Owner's midnight. "Merged today" still counts from the Owner's midnight.
  # The steps give Conductor the data it reads. That data is the merges on the test GitHost, and the rows of the
  # `actions` and `stops` tables as the StateKeeper writes them. Then the real Measures Sensor runs at a fixed time, and
  # the Owner opens the page through the real Endpoint. Each Then step reads the tray by its element ids. It reads each
  # hour's point through the one Query that the page reads, `Queries.Performance.today/1`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-619.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  use Conductor.MeasuresWorld

  alias Conductor.BoardActions
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Scope
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  # Today is Sun 2026-12-20 in the Owner's time zone, America/New_York: it starts at midnight EST, 05:00 UTC.
  @midnight ~U[2026-12-20 05:00:00Z]

  @names ~w(cards_merged queue_wait build_to_merge ci_rounds ci_round_minutes delays change_failure_rate) ++
           ~w(owner_messages_per_card)

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    %{conn: build_conn()}
  end

  # Scenario: A chart stays full after midnight

  defgiven ~r/^Gitea merged 6 Cards between 2 PM and 10 PM yesterday, and 1 Card at 12:40 AM\z/,
           _,
           _context do
    evening_and_night()
  end

  defwhen ~r/^the Owner opens the Progress page at (?<time>\d+:\d\d [AP]M)\z/,
          %{time: time},
          %{conn: conn} do
    {:ok, open(conn, clock(time))}
  end

  defthen ~r/^each of the eight charts shows the hours from 2 AM yesterday to now\z/,
          _,
          %{view: view, today: today} do
    assert Enum.map(today.hours, & &1.at) == for(hour <- -22..1, do: at(hour, 0))

    for name <- @names do
      assert has_element?(view, "#measure-#{name}-chart [data-run]"),
             "no line in the chart of #{name}"
    end

    :ok
  end

  defthen ~r/^the chart of "Build to merge" holds a value for each hour from 2 PM yesterday\z/,
          _,
          context do
    for hour <- -22..1 do
      value = point(context, hour, "build_to_merge")
      if hour < -10, do: assert(value == :not_measured), else: assert(is_integer(value))
    end

    :ok
  end

  # Scenario: A rate measure counts the merges of the last 24 hours

  defgiven ~r/^Gitea merged 5 Cards in the last 24 hours, and their CI rounds took 5, 8, 10, 12 and 44 min\z/,
           _,
           _context do
    # The Card of 44 min merged yesterday, and the Card of 12 min after midnight: the hours since midnight alone would
    # show 12 min.
    for {minutes, merged_at} <- [
          {5, at(-6, 0)},
          {8, at(-5, 0)},
          {10, at(-4, 0)},
          {44, at(-3, 0)},
          {12, at(0, 40)}
        ] do
      [card] = cards(1)
      began = DateTime.add(merged_at, -50 * 60)
      stop(card, "ci-running", began, DateTime.add(began, minutes * 60))
      merged(card, merged_at)
    end

    {:ok, %{now: at(1, 15)}}
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn, now: now} do
    {:ok, open(conn, now)}
  end

  defthen ~r/^"Minutes per CI round" shows the p90 of those 5 rounds\z/,
          _,
          %{view: view} = context do
    # The nearest rank of 90% of 5 is the 5th of 5: 44 min.
    assert point(context, 1, "ci_round_minutes") == 44
    assert has_element?(view, "#measure-ci_round_minutes-value", "44 min")
    :ok
  end

  # Scenario: A merge older than 24 hours leaves the tray

  defgiven ~r/^Gitea merged one Card 25 hours ago and no Card since\z/, _, _context do
    now = at(15, 15)
    [card] = cards(1)
    merged_at = DateTime.add(now, -25 * 3600)
    action(card, "start_engineer", "done", DateTime.add(merged_at, -3600))
    merged(card, merged_at)
    {:ok, %{now: now}}
  end

  defthen ~r/^"Cards merged per hour" counts no merge, and "Build to merge" shows "not measured"\z/,
          _,
          %{view: view, today: today} do
    assert length(today.hours) == 24

    for %{measures: measures} <- today.hours do
      assert Enum.find(measures, &(&1.name == "cards_merged")).value == 0
    end

    assert has_element?(view, "#measure-cards_merged-note", "0 in 24 h")
    assert has_element?(view, "#measure-build_to_merge-value", "not measured")
    :ok
  end

  # Scenario: The merged-today count still starts at midnight

  defgiven ~r/^Gitea merged 6 Cards yesterday evening, and 1 Card at 12:40 AM\z/, _, _context do
    evening_and_night()
  end

  defthen ~r/^the page head shows "Merged today (?<count>\d+)"\z/,
          %{count: count},
          %{view: view} do
    assert has_element?(view, "#merged-today", count)
    :ok
  end

  # Scenario: A quiet night is no hour off goal

  defgiven ~r/^Gitea merged no Card between 11 PM and 9 AM\z/, _, _context do
    for {hour, minute} <- [{-8, 10}, {-8, 40}, {-4, 20}],
        do: cards(1) |> hd() |> merged(at(hour, minute))

    :ok
  end

  defthen ~r/^the line of "Cards merged per hour" is green for each hour before 9 AM\z/,
          _,
          %{view: view, today: today} do
    doc = LazyHTML.from_fragment(render(element(view, "#measure-cards_merged-chart")))
    states = steps(doc)

    # The window starts at 10 AM yesterday, so the step of midnight is the 15th, and the step of 8 AM the 23rd.
    night = for hour <- 0..8, do: at(hour, 0)

    for {%{at: at}, step} <- Enum.with_index(today.hours), at in night do
      assert states[step] == "success", "the hour #{at} is #{states[step]}"
    end

    :ok
  end

  # Scenario: The axis names the clock hours of the window

  defgiven ~r/^the Owner opens the Progress page at (?<time>\d+:\d\d [AP]M)\z/,
           %{time: time},
           %{conn: conn} do
    {:ok, open(conn, clock(time))}
  end

  defwhen ~r/^the tray draws the charts\z/, _, %{view: view} do
    {:ok, %{doc: LazyHTML.from_fragment(render(element(view, "#measure-cards_merged-chart")))}}
  end

  defthen ~r/^the axis shows 6 AM, 12 PM and 6 PM at their hours, 12 AM at midnight, and "now" at the right\z/,
          _,
          %{doc: doc, today: today} do
    labels =
      for text <- LazyHTML.query(doc, "[data-axis] text") do
        {text |> LazyHTML.text() |> String.trim(), hd(LazyHTML.attribute(text, "x"))}
      end

    # The window holds 24 hours from 4 AM yesterday. Hour `i` is at 100 * i / 23 percent of the width.
    x = fn at ->
      i = Enum.find_index(today.hours, &(&1.at == at))
      share = Float.round(100 * i / 23, 1)
      if share == trunc(share), do: "#{trunc(share)}%", else: "#{share}%"
    end

    assert labels == [
             {"6 AM", x.(at(-18, 0))},
             {"12 PM", x.(at(-12, 0))},
             {"6 PM", x.(at(-6, 0))},
             {"12 AM", x.(at(0, 0))},
             {"now", "100%"}
           ]

    :ok
  end

  # Gitea merges 6 Cards between 2 PM and 10 PM yesterday, and 1 more at 12:40 AM today. The Engineer of each Card
  # started an hour before its merge, and its one CI round took 10 minutes.
  defp evening_and_night do
    for {hour, minute} <- [{-10, 10}, {-9, 30}, {-7, 0}, {-6, 45}, {-4, 20}, {-2, 50}, {0, 40}],
        do: cards(1) |> hd() |> build(at(hour, minute))

    :ok
  end

  defp build(card, merged_at) do
    action(card, "start_engineer", "done", DateTime.add(merged_at, -3600))
    stop(card, "ci-running", DateTime.add(merged_at, -600), merged_at)
    merged(card, merged_at)
  end

  # The time `hour`:`minute` EST from today's midnight; a negative hour is yesterday.
  defp at(hour, minute), do: DateTime.add(@midnight, hour * 3600 + minute * 60)

  # The time of a clock text of today, such as "1:15 AM".
  defp clock(text) do
    [_all, hour, minute, half] = Regex.run(~r/^(\d+):(\d\d) ([AP]M)\z/, text)
    hour = rem(String.to_integer(hour), 12) + if(half == "PM", do: 12, else: 0)
    at(hour, String.to_integer(minute))
  end

  # The Measures Sensor reads the last 24 hours at `now`, then the Owner opens the page and the test reads the page's
  # one Query.
  defp open(conn, now) do
    MeasuresPass.run(now)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    {:ok, today} = Performance.today(Scope.for_account(LinuxUserHeader.owner(), :owner))
    %{view: view, today: today}
  end

  # The value of the measure `name` at the hour that starts at `hour`:00 EST from today's midnight.
  defp point(%{today: today}, hour, name), do: value_at(today, at(hour, 0), name)

  # The state of each step of the line, from each hour to the next, by the place of its first hour.
  defp steps(doc) do
    for run <- LazyHTML.query(doc, "[data-run]"),
        [state] = LazyHTML.attribute(run, "data-state"),
        [from] = LazyHTML.attribute(run, "data-from"),
        [to] = LazyHTML.attribute(run, "data-to"),
        step <- String.to_integer(from)..(String.to_integer(to) - 1)//1,
        into: %{},
        do: {step, state}
  end
end
