defmodule Conductor.Features.Conductor182Test do
  # dendral/conductor#182: the Owner opens /progress and sees one lane for each active Engineer (its Card, its state,
  # its time in that state and the newest line of its Action log), the Owner's to-do list of Delays, the TechLead's
  # list of Waits under budget, and today's six Performance measures by the hour (conductor#581). Conductor writes no
  # `Now:` label and no `Delay` label on the Board any more; a Delay still sends one email.
  # The scenarios run as the tests of conductor#83 do: the board reconcile on the test GitHost
  # (test/support/adapters/git_host/fake.ex), the hooks of each Engineer (Conductor.Inputs.HookPass), and one Poller
  # pass at a fixed time, then each Command it picked. The measures come from the merges on the test GitHost, which
  # the real Measures Sensor reads. The Owner opens the page through the real Endpoint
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
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.BrowserAssets
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Action
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StoryPictures
  alias Conductor.Test.ApprovalComments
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
    drag_into_build(waiting)
    Fake.open_pull_request(waiting, "commit-1")
    Fake.set_ci(waiting, "pending")
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    ends_turn(waiting, @t0, "Pushed. CI runs.")
    reconcile()

    HookPass.send(working, "UserPromptSubmit", later(@t0, 60), %{"prompt" => "Go on."})

    pass(later(@t0, 5 * 60))
    assert [%Stop{cause: "ci-running", began_at: @t0, ended_at: nil}] = stops(waiting)
    assert stops(working) == []
    {:ok, %{waiting: waiting}}
  end

  defwhen ~r/^the Owner opens \/progress\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  # The Engineer Card of conductor#485 shows only its Card: the pill of its state and its time on its strip. It shows no
  # now line, so no time in the state and no line of the Action log.
  defthen ~r/^each Card shows its state and its time\z/,
          _,
          %{view: view, card: working, waiting: waiting} do
    assert has_element?(view, "#{lane(working)}-pill", "Working")
    assert has_element?(view, "#{lane(working)}-time", "4m")
    assert has_element?(view, "#{lane(waiting)}-pill", "CI")
    assert has_element?(view, "#{lane(waiting)}-time", "5m")
    refute has_element?(view, "#{lane(working)}-now")
    :ok
  end

  # Scenario: The Owner's to-do list shows only Delays

  defgiven ~r/^one Delay and one Wait under budget\z/, _, %{card: delayed} do
    waits = new_card()
    pass(later(@t0, -60))

    # An owner-decision Stop past its 30-minute budget is a Delay: an Engineer on a permission dialog. Before
    # conductor#492 a no-reason Stop of a pull request with no CI was the Delay; no Card state gives no-reason now.
    # Before conductor#650 an idle Engineer with no pull request was, which waits on the TechLead now.
    drag_into_build(delayed)

    HookPass.send(delayed, "Notification", @t0, %{
      "notification_type" => "permission_prompt",
      "message" => "Claude needs your permission to use Bash"
    })

    # A ci-failed Stop of 5 minutes is under its 15-minute budget.
    drag_into_build(waits)
    Fake.open_pull_request(waits, "commit-2")
    Fake.ci_failed(waits)
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    ends_turn(waits, later(@t0, 26 * 60), "I read the red CI log.")
    reconcile()

    pass(later(@t0, 31 * 60))
    assert [%Stop{cause: "owner-decision", delayed_at: %DateTime{}}] = stops(delayed)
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

  # Scenario: The Owner sees the Performance measures and their trend

  # Today, Mon 2026-12-07: three Cards merged, at 8:10, 9:20 and 10:05 AM EST. The Engineer of Card A started at
  # 7:10 AM, and the others have no start, so "Build to merge" counts A only.
  defgiven ~r/^the merges of today, read by the Measures Sensor at 10:30 AM\z/, _, _context do
    [a, b, c] = for _n <- 1..3, do: "conductor##{System.unique_integer([:positive])}"
    Fake.put_merge(a, ~U[2026-12-07 13:10:00Z], "merge-a", "success")
    Fake.put_merge(b, ~U[2026-12-07 14:20:00Z], "merge-b", "success")
    Fake.put_merge(c, ~U[2026-12-07 15:05:00Z], "merge-c", "success")

    Repo.insert!(%Action{
      card: a,
      command: "start_engineer",
      reason: "r",
      result: "done",
      at: ~U[2026-12-07 12:10:00Z]
    })

    # The TechLead chat log cannot be read: the Owner messages per Card have no data.
    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:error, :eacces} end)
    ExUnit.CaptureLog.capture_log(fn -> MeasuresPass.run(~U[2026-12-07 15:30:00Z]) end)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defthen ~r/^the page shows each of the ten measures, its goal and its line over the last 24 hours\z/,
          _,
          %{view: view} do
    for {name, goal} <- measures() do
      assert has_element?(view, "#measure-#{name}"), "the page shows #{name}"
      # Each measure stands in the section of its goal (conductor#582).
      assert has_element?(view, "#performance-#{String.downcase(goal)} #measure-#{name}")
    end

    # Each hour of the last 24 hours, from 11 AM yesterday to 10 AM, is one point of the Cards merged (conductor#619).
    [points | _runs] = view |> element("#measure-cards_merged") |> render() |> points()
    assert length(points) == 24
    # "Build to merge" has a point from 8 AM on, when A merged: 3 points, all 1 h.
    [points | _runs] = view |> element("#measure-build_to_merge") |> render() |> points()
    assert length(points) == 3
    assert has_element?(view, "#measure-build_to_merge-value", "1 h")
    assert has_element?(view, "#performance", "last 24 hours")
    :ok
  end

  defthen ~r/^a measure with no data shows "not measured"\z/, _, %{view: view} do
    assert has_element?(view, "#measure-owner_messages_per_card-value", "not measured")
    refute has_element?(view, "#measure-owner_messages_per_card [data-chart]")
    # A count of no Delay is a count, not "no data".
    assert has_element?(view, "#measure-delays-value", "0")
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
  # its baseline, and Conductor.StoryPictures does the same for each story page of the components, once in a job.
  defwhen ~r/^the visual test opens the page in each data state at 1440 px and 390 px\z/,
          _,
          _context do
    BrowserAssets.stylesheet()
    # First the story pages: their save empties the folder that holds the pages below.
    stories = StoryPictures.run()
    %{pages: pages} = ProgressPages.save()

    # Only this file and its projects: the landing projects need the server of conductor_46_test.exs.
    {output, status} =
      System.cmd(
        "npx",
        [
          "playwright",
          "test",
          "progress.spec.mjs",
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
    StoryPictures.assert_passed(stories)
    assert status == 0, output

    # One more test of the page: "progress scrolled" (conductor#465); and one more of each state: its drawers open
    # (conductor#485); and the section Capacity in dark and in light (conductor#732).
    assert output =~ "#{(2 * length(pages) + 3) * 2} passed", output

    # Each saved page holds each panel of the approved design.
    for %{file: file} <- pages,
        panel <- ~w(owner-to-do tech-lead-to-do lanes performance) do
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
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    ends_turn(card, @t0, "Pushed. CI runs.")
    reconcile()
    :ok
  end

  # The Stop shows after 2 minutes, becomes a Delay past its 30-minute budget, and ends when CI ends. A
  # prompt does not end it (conductor#747).
  defwhen ~r/^Conductor handles the Stop\z/, _, %{card: card} do
    Flow.with_flow(fn ->
      pass(later(@t0, 3 * 60))
      pass(later(@t0, 30 * 60 + 10))
      HookPass.send(card, "UserPromptSubmit", later(@t0, 31 * 60), %{"prompt" => "Go on."})
      Fake.ci_failed(card)
      reconcile()
      pass(later(@t0, 31 * 60 + 10))
    end)

    assert [%Stop{cause: "ci-running", delayed_at: %DateTime{}, ended_at: %DateTime{}}] =
             stops(card)

    :ok
  end

  defthen ~r/^the Card on the Board gets no Now: label and no Delay label\z/, _, %{card: card} do
    refute Enum.any?(Fake.labels(card), &String.starts_with?(&1, "Now: "))
    refute "Delay" in Fake.labels(card)
    assert ApprovalComments.others_ok(Fake.comments(card)) == {:ok, []}
    :ok
  end

  # conductor#650: only a Delay that the Owner ends emails the Owner; CI ends this one, so the TechLead's list holds it.
  defthen ~r/^the Delay sends no email to the Owner, as CI ends its Stop\z/, _, %{card: card} do
    # Only the alerts of this Card: a Card of an earlier test may still have an open Stop.
    assert Flow.alerts(card) == []
    :ok
  end

  # The ten measures of `Conductor.Core.Measures`, in its order, with their goals.
  defp measures,
    do: [
      {"cards_merged", "Speed"},
      {"queue_wait", "Speed"},
      {"build_to_merge", "Speed"},
      {"ci_rounds", "Speed"},
      {"ci_round_minutes", "Speed"},
      {"page_load", "Speed"},
      {"delays", "Reliability"},
      {"change_failure_rate", "Reliability"},
      {"owner_messages_per_card", "Reliability"},
      {"rule_breaks_per_100", "Reliability"}
    ]

  # The points of the polyline of `html`, as {x, y}.
  # The points of each line of the chart in `html`: each run of one state draws the whole line, `M x,y L x,y ...`
  # (conductor#582).
  defp points(html) do
    for [list] <- Regex.scan(~r/ d="M([^"]+)"/, html, capture: :all_but_first) do
      for pair <- String.split(list, " L", trim: true) do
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
