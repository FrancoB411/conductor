defmodule Conductor.Features.Conductor182Test do
  # dendral/conductor#182: the Owner opens /progress and sees one lane for each active Engineer (its Card, its state,
  # its time in that state and the newest line of its Action log), the Owner's to-do list of Delays, the TechLead's
  # list of Waits under budget, the daily burn-down of the roadmap milestone next to the roadmap graph, and the nine
  # Performance measures with their trend over 4 weeks. Conductor writes no `Now:` label and no `Delay` label on the
  # Board any more; a Delay still sends one email.
  # The scenarios run as the tests of conductor#83 do: the board reconcile on the test GitHost
  # (test/support/adapters/git_host/fake.ex), the hooks of each Engineer (Conductor.Inputs.HookPass), and one Poller
  # pass at a fixed time, then each Command it picked. The Dependencies Fact and the measures of card 94 are recorded
  # data, as the GitHost Sensor and the StateKeeper write them. The Owner opens the page through the real Endpoint
  # (Phoenix.LiveViewTest), and each Then step finds each value by its element id.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-182.feature"

  # The visual scenario runs Playwright over the story pages and the Progress page at two widths, which took more than
  # the default 60 seconds on a busy CI runner (conductor#464), as for the visual tests of conductor_406_test.exs.
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StoryPages
  alias ConductorWeb.ProgressPages

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  @visual Path.expand("../visual", __DIR__)

  # Each scenario gets its own Card on the test GitHost, and the Owner's browser.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, %{card: card}} = BoardActions.start_board()
    [card: card, conn: build_conn()]
  end

  # Scenario: The Owner sees each active Card and its time in state

  defgiven ~r/^two Cards in Build, one working and one waiting on CI for 5 minutes\z/,
           _,
           %{card: working} do
    waiting = new_card()
    pass(later(@t0, -60))

    drag_into_build(working)
    HookPass.send(working, "UserPromptSubmit", later(@t0, 60), %{"prompt" => "Go on."})

    drag_into_build(waiting)
    Fake.open_pull_request(waiting, "commit-1")
    Fake.set_ci(waiting, "pending")
    reconcile()
    ends_turn(waiting, @t0, "Pushed. CI runs.")

    pass(later(@t0, 5 * 60))
    assert [%Stop{cause: "ci-running", began_at: @t0, ended_at: nil}] = stops(waiting)
    assert stops(working) == []
    {:ok, %{waiting: waiting}}
  end

  defwhen ~r/^the Owner opens \/progress\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    {:ok, %{view: view}}
  end

  defthen ~r/^each Card shows its state and its time in that state\z/,
          _,
          %{view: view, card: working, waiting: waiting} do
    # The Lane cards of conductor#427: the pill of the state, and the time in it on the now line.
    assert has_element?(view, "#{lane(working)}-pill", "Working")
    assert has_element?(view, "#{lane(working)}-since", "for 4m")
    assert has_element?(view, "#{lane(waiting)}-pill", "CI")
    assert has_element?(view, "#{lane(waiting)}-since", "for 5m")
    :ok
  end

  defthen ~r/^each Card shows the newest line of its Action log\z/,
          _,
          %{view: view, card: working, waiting: waiting} do
    for card <- [working, waiting] do
      {:ok, actions} = StateKeeper.actions_of(card)
      assert actions != [], "#{card} has an Action log"
      newest = List.last(actions)
      assert has_element?(view, "#{lane(card)}-now", newest.reason)
    end

    :ok
  end

  # Scenario: The Owner's to-do list shows only Delays

  defgiven ~r/^one Delay and one Wait under budget\z/, _, %{card: delayed} do
    waits = new_card()
    pass(later(@t0, -60))

    # A no-reason Stop past its 10-minute budget is a Delay.
    drag_into_build(delayed)
    Fake.open_pull_request(delayed, "commit-1")
    Fake.set_ci(delayed, nil)
    reconcile()
    ends_turn(delayed, @t0, "Done for now.")

    # A ci-failed Stop of 5 minutes is under its 15-minute budget.
    drag_into_build(waits)
    Fake.open_pull_request(waits, "commit-2")
    Fake.ci_failed(waits)
    reconcile()
    ends_turn(waits, later(@t0, 6 * 60), "I read the red CI log.")

    pass(later(@t0, 11 * 60))
    assert [%Stop{cause: "no-reason", delayed_at: %DateTime{}}] = stops(delayed)
    assert [%Stop{cause: "ci-failed", delayed_at: nil}] = stops(waits)
    {:ok, %{waits: waits}}
  end

  defthen ~r/^the Owner's list shows the Delay only\z/,
          _,
          %{view: view, card: delayed, waits: waits} do
    assert has_element?(view, "#owner-to-do-#{dom(delayed)}")
    refute has_element?(view, "#owner-to-do-#{dom(waits)}")

    # The Wait is on the TechLead's list, and the Delay is not.
    assert has_element?(view, "#tech-lead-to-do-#{dom(waits)}")
    refute has_element?(view, "#tech-lead-to-do-#{dom(delayed)}")
    :ok
  end

  # Scenario: Conductor counts the burn-down of the milestone each day

  # The Dependencies Fact as the GitHost Sensor reads it from the milestone: 33 open Cards, one of which waits on
  # another, and 2 closed Cards.
  defgiven ~r/^the Feature parity milestone holds 35 Cards, and 2 of them are closed\z/,
           _,
           _context do
    # A fresh StateKeeper: the day of its last count lives in its memory, and an earlier test may have counted this day.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    cards =
      Map.new(1..33, fn n ->
        blockers = if n == 2, do: ["conductor#1"], else: []
        {"conductor##{n}", %{title: "Card #{n}", blockers: blockers}}
      end)

    :ok =
      StateKeeper.update(%Dependencies{
        cards: cards,
        milestone: %{title: "Feature parity", open: 33, closed: 2}
      })

    :ok
  end

  # The day's count runs at the first Clock Fact of the day; a later one that day saves no second row.
  defwhen ~r/^the day's count runs and the Owner opens \/progress\z/, _, %{conn: conn} do
    pass(@t0)
    pass(later(@t0, 60))
    {:ok, view, _html} = live(conn, "/progress")
    {:ok, %{view: view}}
  end

  defthen ~r/^the page shows a row with the date, Total 35, Closed 2 and Open 33\z/,
          _,
          %{view: view} do
    row = "#burn-down-2026-12-07"
    assert has_element?(view, row <> " [data-col=day]", "2026-12-07")
    assert has_element?(view, row <> " [data-col=total]", "35")
    assert has_element?(view, row <> " [data-col=closed]", "2")
    assert has_element?(view, row <> " [data-col=open]", "33")

    # The tray of the top Lane card is the page's graph of the milestone (conductor#427): no Roadmap panel.
    refute has_element?(view, "#roadmap")
    :ok
  end

  # The steps typed only the GitHost's answer: the StateKeeper saved one row for the day from it.
  defthen ~r/^no person typed the row\z/, _, _context do
    assert {:ok, [%{day: ~D[2026-12-07], total: 35, closed: 2, open: 33}]} =
             StateKeeper.burn_down()

    :ok
  end

  # Scenario: The Owner sees the Performance measures and their trend

  # The measures of the ISO weeks 2026-W46 to 2026-W49, as the StateKeeper of card 94 saves them. Each week's lead time
  # is one day shorter; no week counts tokens.
  defgiven ~r/^the measures of card 94 for each of the last 4 weeks\z/, _, _context do
    weeks =
      [{"2026-W46", ~U[2026-11-09 00:00:00Z]}, {"2026-W47", ~U[2026-11-16 00:00:00Z]}] ++
        [{"2026-W48", ~U[2026-11-23 00:00:00Z]}, {"2026-W49", ~U[2026-11-30 00:00:00Z]}]

    rows =
      for {{period, from}, i} <- Enum.with_index(weeks),
          {name, goal, target, value} <- measures(i) do
        %{
          period: period,
          from: from,
          name: name,
          value: %{"v" => value},
          goal: goal,
          target: target,
          saved_at: DateTime.add(from, 7, :day)
        }
      end

    {36, _rows} = Repo.insert_all(Measure, rows)

    # The first Clock Fact of the week 2026-W50: the last 4 weeks are 2026-W46 to 2026-W49.
    pass(~U[2026-12-07 01:00:00Z])
    :ok
  end

  defthen ~r/^the page shows each of the nine measures, its goal and its trend over the 4 weeks\z/,
          _,
          %{view: view} do
    for {name, goal, _target, _value} <- measures(0) do
      assert has_element?(view, "#measure-#{name}"), "the page shows #{name}"
      assert has_element?(view, "#measure-#{name}-goal", goal)

      if name != "tokens_per_card" do
        [points] = view |> element("#measure-#{name} polyline") |> render() |> points()
        assert length(points) == 4, "#{name} has one point for each of the 4 weeks"
      end
    end

    # The lead time falls from 4 days to 1 day: the line goes from high to low.
    [points] = view |> element("#measure-lead_time polyline") |> render() |> points()
    {_x1, y1} = hd(points)
    {_x4, y4} = List.last(points)
    assert y1 < y4
    assert has_element?(view, "#measure-lead_time-value", "1 d")
    :ok
  end

  defthen ~r/^a measure with no data shows "not measured"\z/, _, %{view: view} do
    assert has_element?(view, "#measure-tokens_per_card-value", "not measured")
    refute has_element?(view, "#measure-tokens_per_card polyline")
    :ok
  end

  # Scenario: The Progress page matches its approved design (tagged e2e: a real browser takes the pictures)
  # The approved screen is test/visual/designs/progress.html (card 248), and the story states of its parts are the
  # storybook pages of storybook/screen/. The visual test snapshots both at 1440 px and 390 px.

  defgiven ~r/^the approved design of the Progress page, and the story states of its components\z/,
           _,
           _context do
    design = File.read!(Path.join(@visual, "designs/progress.html"))
    states = ProgressPages.states()
    assert Enum.map(states, & &1.state) == ~w(empty one short long error)

    for %{state: state} <- states do
      assert design =~ ~s(data-state="#{state}"), "the design shows the state #{state}"
    end

    {:ok, %{design: design}}
  end

  # The page in each data state, drawn by the real LiveView from what its Queries would give, is saved with the app's
  # stylesheet (ConductorWeb.ProgressPages); test/visual/progress.spec.mjs opens each one at both widths and compares its picture with
  # its baseline, and test/visual/stories.spec.mjs does the same for each story page of the components.
  defwhen ~r/^the visual test opens the page in each data state at 1440 px and 390 px\z/,
          _,
          _context do
    Mix.Task.rerun("tailwind", ["conductor"])
    %{pages: stories} = StoryPages.save()
    %{pages: pages} = ProgressPages.save()

    # Only these two files and their projects: the landing projects need the server of conductor_46_test.exs.
    {output, status} =
      System.cmd(
        "npx",
        [
          "playwright",
          "test",
          "stories.spec.mjs",
          "progress.spec.mjs",
          "--project=1440",
          "--project=390",
          "--project=progress-1440",
          "--project=progress-390"
        ],
        cd: @visual,
        stderr_to_stdout: true
      )

    {:ok, %{output: output, status: status, pages: pages, stories: stories}}
  end

  defthen ~r/^each picture matches its approved design, and each component matches its story states\z/,
          _,
          %{output: output, status: status, pages: pages, stories: stories, design: design} do
    assert status == 0, output
    # One more test of the page: "progress scrolled" (conductor#465).
    assert output =~ "#{(length(pages) + 1 + StoryPages.tests(stories)) * 2} passed", output

    # Each saved page holds each panel of the approved design.
    for %{file: file} <- pages,
        panel <- ~w(owner-to-do tech-lead-to-do lanes burn-down performance) do
      assert design =~ ~s(id="#{panel}")

      assert File.read!(Path.join(ProgressPages.out(), file)) =~ ~s(id="#{panel}"),
             "#{file} shows #{panel}"
    end

    :ok
  end

  # Scenario: Conductor writes no state label

  defgiven ~r/^a Card that stops on CI and then goes on\z/, _, %{card: card} do
    pass(later(@t0, -60))
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    reconcile()
    ends_turn(card, @t0, "Pushed. CI runs.")
    :ok
  end

  # The Stop shows after 2 minutes, becomes a Delay past its 30-minute budget, and ends at the next prompt.
  defwhen ~r/^Conductor handles the Stop\z/, _, %{card: card} do
    Flow.with_flow(fn ->
      pass(later(@t0, 3 * 60))
      pass(later(@t0, 30 * 60 + 10))
      HookPass.send(card, "UserPromptSubmit", later(@t0, 31 * 60), %{"prompt" => "Go on."})
      pass(later(@t0, 31 * 60 + 10))
    end)

    assert [%Stop{cause: "ci-running", delayed_at: %DateTime{}, ended_at: %DateTime{}}] =
             stops(card)

    :ok
  end

  defthen ~r/^the Card on the Board gets no Now: label and no Delay label\z/, _, %{card: card} do
    refute Enum.any?(Fake.labels(card), &String.starts_with?(&1, "Now: "))
    refute "Delay" in Fake.labels(card)
    assert Fake.comments(card) == {:ok, []}
    :ok
  end

  defthen ~r/^a Delay still sends one email to the Owner\z/, _, %{card: card} do
    # Only the alerts of this Card: a Card of an earlier test may still have an open Stop.
    assert [text] = Flow.alerts(card)
    assert text =~ "ci-running"
    :ok
  end

  # The nine measures of `Conductor.Core.Measures`, in its order, for the week `i` of 0 to 3: each with its goal, its
  # target, and its value as the measures table holds it.
  defp measures(i),
    do: [
      {"lead_time", "Speed", nil,
       %{
         "median" => (4 - i) * 86_400,
         "slowest" => %{"card" => "conductor#9", "seconds" => 5 * 86_400}
       }},
      {"deploy_frequency", "Speed", nil, 3 + i},
      {"change_failure_rate", "Reliability", nil, 0.2 - i * 0.05},
      {"time_to_restore", "Reliability", nil, %{"median" => 2400 - i * 300, "longest" => 3600}},
      {"owner_touches_per_card", "Reliability", nil, 2.5 - i * 0.5},
      {"tokens_per_card", "Speed", nil, "not measured"},
      {"owner_messages_per_card", "Reliability", 2, 4 - i},
      {"owner_moves", "Reliability", 0, 3 - i},
      {"owner_merges", "Reliability", 0, 1}
    ]

  # The points of the polyline of `html`, as {x, y}.
  defp points(html) do
    for [list] <- Regex.scan(~r/points="([^"]+)"/, html, capture: :all_but_first) do
      for pair <- String.split(list, " ", trim: true) do
        [x, y] = String.split(pair, ",")
        {String.to_float(x), String.to_float(y)}
      end
    end
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  # The Lane card of `card`, as the page names it: `conductor#12` gives `#lanes-stack-conductor-12`.
  defp lane(card), do: "#lanes-stack-" <> String.replace(card, "#", "-")

  # `card` as the page names its to-do row: `conductor#12` gives `conductor-12`.
  defp dom(card), do: String.replace(card, "#", "-")

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp ends_turn(card, at, message),
    do: HookPass.send(card, "Stop", at, %{"last_assistant_message" => message})

  defp later(time, seconds), do: DateTime.add(time, seconds)

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
