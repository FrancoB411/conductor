defmodule Conductor.Features.Conductor569Test do
  # dendral/conductor#569: each change of the Progress page moves into place, once, from its event, in the motion of
  # the mockup that the Owner approved on 2026-12-18 (test/visual/designs/progress-motion.html), and the Graph cards
  # show Done, Draft, Pending and Live apart.
  #
  # Each scenario records two milestones (Conductor.MilestoneWorld) and runs the Engineers of the world below through
  # the board reconcile and the hooks, as conductor_497_test.exs does. The scenarios of the motion start Conductor on a
  # free port (Conductor.MenuBrowser) and run one test of test/visual/progress_motion.spec.mjs in a real browser. The
  # spec changes the world while the page stays open: each change is one step of Conductor.StepServer, which runs the
  # Elixir function of the step below. The scenario of reduced motion runs each test of the spec in the project
  # `progress-motion-reduced`, in order, against one world. The scenario of the Graph cards opens the page through the
  # real Endpoint (Phoenix.LiveViewTest).
  #
  # The letters of a scenario name Cards of the world: A is conductor#21 and B conductor#22, but the B whose Stop
  # becomes a Delay is conductor#24, so the reduced run merges one Card and delays another.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and the browser's LiveView
  # processes and the steps share the sandbox of the database.
  use Cabbage.Feature, async: false, file: "conductor-569.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1, open_drawer: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.Inputs.HookPass
  alias Conductor.MenuBrowser
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StepServer

  @endpoint ConductorWeb.Endpoint

  # The browser steps build the assets and run Playwright, so they may take more than ExUnit's 60 s. A tuple, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(8)}

  # Mon 2026-12-07, 3:00 PM EST: the time of the last Clock Fact when the page opens.
  @now ~U[2026-12-07 20:00:00Z]

  @a "conductor#21"
  @b "conductor#22"
  @c "conductor#23"
  @delayed_later "conductor#24"
  @delayed "conductor#25"

  # Milestone 1 holds a closed Card, a Card in Draft, a Card in Build that no Engineer works on, and A, B and the Card
  # that becomes a Delay. Milestone 2 holds C. So the Milestones panel shows two drawers.
  @milestones [
    {1, "Motion first",
     %{
       "conductor#11" => {false, []},
       "conductor#12" => {true, ["conductor#11"], "Draft"},
       "conductor#13" => {true, [@a], "Build"},
       @a => {true, [], "Build"},
       @b => {true, ["conductor#11"], "Build"},
       @delayed_later => {true, [], "Build"}
     }},
    {2, "Motion second",
     %{"conductor#31" => {true, [@c]}, "conductor#32" => {false, []}, @c => {true, []}}}
  ]

  @spec_file "progress_motion.spec.mjs"
  @tests [
    "a new Lane card is just there",
    "a merged Lane card is covered, then removed",
    "a press glides the card to the top",
    "the times roll digit by digit",
    "a new Delay glows once",
    "a milestone drawer rolls open and rolls up",
    "the tray link arrives at an open drawer"
  ]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()
    MilestoneWorld.record(@milestones)
    Fake.add_card(@delayed)
    clock = start_supervised!({Agent, fn -> @now end})
    run_world()
    [conn: build_conn(), clock: clock]
  end

  # A works since 4h 59m; B, the later Delay and the Delay since 34m. B has a pull request whose CI runs. The Delay's
  # Engineer ended its turn 31 minutes ago: its Stop is a Delay now.
  defp run_world do
    EngineerRuns.pass(later(@now, -5 * 3600))
    drag_into_build(@a)
    prompt(@a, later(@now, -(4 * 3600 + 59 * 60)))
    for card <- [@b, @delayed_later, @delayed], do: :ok = start_at(card, later(@now, -34 * 60))

    Fake.open_pull_request(@b, "commit-b")
    Fake.set_ci(@b, "pending")
    reconcile()
    becomes_delay(@delayed, later(@now, -31 * 60))
  end

  # The Engineer of `card` ends its turn at `at` with no pull request. The board reconcile and a pass 3 minutes later
  # open its owner-decision Stop, and a pass 31 minutes after `at` finds it past its 30-minute budget: a Delay.
  defp becomes_delay(card, at) do
    ends_turn(card, at)
    reconcile()
    EngineerRuns.pass(later(at, 3 * 60))
    EngineerRuns.pass(later(at, 31 * 60))
  end

  defp start_at(card, at) do
    drag_into_build(card)
    prompt(card, at)
  end

  defp prompt(card, at), do: HookPass.send(card, "UserPromptSubmit", at, %{"prompt" => "Go on."})

  # The changes that the spec asks for, each at the next minute of the world's clock.
  defp steps(clock),
    do: %{
      "start" => fn -> start(clock) end,
      "merge" => fn -> merge(clock) end,
      "tick" => fn -> clock_fact(clock) end,
      "delay" => fn -> delay(clock) end
    }

  # Conductor starts C's Engineer.
  defp start(clock) do
    now = tick(clock, 60)
    start_at(@c, now)
    EngineerRuns.pass(now)
  end

  # Gitea merges B's pull request: Conductor moves B to Done, and its Lane leaves the stack.
  defp merge(clock) do
    Fake.ci_passed(@b)
    Fake.owner_merges(@b)
    reconcile()
    EngineerRuns.pass(tick(clock, 60))
  end

  # A Clock Fact publishes no Event, so the page loads its snapshot at the next Event: here the Event of a move of the
  # Engineer limit, which goes to the subscribers only and picks no Command.
  defp clock_fact(clock) do
    EngineerRuns.pass(tick(clock, 60))
    EventBus.publish(%LimitChanged{from: 6, to: 6, period: "2026-W50", text: "The limit stays."})
  end

  # The later Delay's Engineer ends its turn with no pull request, and its Stop becomes a Delay.
  defp delay(clock) do
    becomes_delay(@delayed_later, tick(clock, 60))
    tick(clock, 31 * 60)
  end

  defp tick(clock, seconds),
    do: Agent.get_and_update(clock, &{later(&1, seconds), later(&1, seconds)})

  # Opens Conductor and the step server for the spec.
  defp browser(clock),
    do: %{url: MenuBrowser.serve(), env: [{"STEP_URL", StepServer.serve(steps(clock))}]}

  defp spec(%{url: url, env: env}, test, project \\ "progress-motion"),
    do: MenuBrowser.run(@spec_file, url, test, [project], env)

  # Scenario: A new Lane card is just there, and the cards in front make room

  defgiven ~r/^the Engineers panel shows the Lane cards of A and B, with B on top\z/, _, %{
    clock: clock
  } do
    {:ok, %{browser: browser(clock)}}
  end

  defwhen ~r/^Conductor starts C's Engineer and the page loads its snapshot again\z/, _, _ do
    :ok
  end

  defthen ~r/^C's Lane card shows at its place at once, with no slide and no flash\z/, _, %{
    browser: browser
  } do
    spec(browser, Enum.at(@tests, 0))
  end

  defthen ~r/^each card in front of it slides down in 520 ms on cubic-bezier\(\.42,0,\.58,1\)\z/,
          _,
          _ do
    # The spec of the step above checks each slide: its duration, its curve, and that it moves `transform` only.
    :ok
  end

  # Scenario: A merged Lane card is covered, then removed

  defgiven ~r/^the Engineers panel shows the Lane cards of A, B and C, with C on top\z/, _, %{
    clock: clock
  } do
    start(clock)
    {:ok, %{browser: browser(clock)}}
  end

  defwhen ~r/^Gitea merges B's pull request and the page loads its snapshot again\z/, _, _ do
    :ok
  end

  defthen ~r/^B's Lane card stays under the other cards, with no fade\z/, _, %{browser: browser} do
    spec(browser, Enum.at(@tests, 1))
  end

  defthen ~r/^each card in front of it slides up over it in 520 ms on the same curve\z/, _, _ do
    :ok
  end

  defthen ~r/^the page removes B's Lane card after every slide ends, and no card moves after that\z/,
          _,
          _ do
    :ok
  end

  # Scenario: A press glides the card to the top

  defwhen ~r/^the Owner presses A's strip\z/, _, _ do
    :ok
  end

  defthen ~r/^A's Lane card glides to the top in 380 ms, and the cards and panels below it glide too\z/,
          _,
          %{browser: browser} do
    spec(browser, Enum.at(@tests, 2))
  end

  # Scenario: The times roll digit by digit

  defgiven ~r/^A's Lane card shows the time "4h 59m"\z/, _, %{conn: conn, clock: clock} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#lanes-stack-conductor-21-time", "4h 59m")
    {:ok, %{browser: browser(clock)}}
  end

  defwhen ~r/^a Clock Fact comes and the page loads its snapshot again\z/, _, _ do
    :ok
  end

  defthen ~r/^each changed digit of the time and of the ETA rolls up in 320 ms, and each other digit stays still\z/,
          _,
          %{browser: browser} do
    spec(browser, Enum.at(@tests, 3))
  end

  # Scenario: A new Delay glows once

  defgiven ~r/^the Owner's to-do list shows one Delay\z/, _, %{conn: conn, clock: clock} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#owner-to-do-conductor-25")
    refute has_element?(view, "#owner-to-do-conductor-24")
    {:ok, %{browser: browser(clock)}}
  end

  defwhen ~r/^B's Stop becomes a Delay and the page loads its snapshot again\z/, _, _ do
    :ok
  end

  defthen ~r/^B's new row and B's Lane card glow once in 1600 ms\z/, _, %{browser: browser} do
    spec(browser, Enum.at(@tests, 4))
  end

  defthen ~r/^the row that was there does not glow, and no row glows when the page loads\z/,
          _,
          _ do
    :ok
  end

  # Scenario: A milestone drawer rolls open and rolls up

  defgiven ~r/^the Milestones panel shows two closed drawers\z/, _, %{conn: conn, clock: clock} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#milestone-1:not([open])")
    assert has_element?(view, "#milestone-2:not([open])")
    {:ok, %{browser: browser(clock)}}
  end

  defwhen ~r/^the Owner presses the head of the first drawer\z/, _, _ do
    :ok
  end

  defthen ~r/^its graph rolls down in 360 ms, and the drawer and panel below it glide down in step\z/,
          _,
          %{browser: browser} do
    spec(browser, Enum.at(@tests, 5))
  end

  defwhen ~r/^the Owner presses the head again\z/, _, _ do
    :ok
  end

  defthen ~r/^the graph rolls up in 360 ms on the mirrored curve, and the drawer closes when the roll ends\z/,
          _,
          _ do
    :ok
  end

  # Scenario: The tray link arrives at an open drawer

  defgiven ~r/^the drawer of the top card's milestone is closed and out of view\z/, _, %{
    clock: clock
  } do
    {:ok, %{browser: browser(clock)}}
  end

  defwhen ~r/^the Owner presses the tray link\z/, _, _ do
    :ok
  end

  defthen ~r/^the drawer rolls open while the page scrolls smoothly to it\z/, _, %{
    browser: browser
  } do
    spec(browser, Enum.at(@tests, 6))
  end

  defthen ~r/^the top card's Graph card gets one outline after the roll and the scroll end\z/,
          _,
          _ do
    :ok
  end

  # Scenario: The Graph cards show their state

  defgiven ~r/^a milestone with a closed Card, an open Card in Draft, an open Card in Build with no Engineer, and a running Card\z/,
           _,
           _ do
    :ok
  end

  defwhen ~r/^the Owner opens its drawer\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    # The browser opens the drawer, and the drawer asks the page for its graph (conductor#603).
    _html = open_drawer(view, "milestone-1")
    {:ok, %{view: view}}
  end

  defthen ~r/^the closed Card is Done: a solid dim outline\z/, _, %{view: view} do
    assert state(view, "conductor#11") == {"done", "Done"}
    :ok
  end

  defthen ~r/^the Draft Card has a dotted outline of 3 px dashes and 5 px gaps, with a solid pill\z/,
          _,
          %{view: view} do
    assert state(view, "conductor#12") == {"draft", "Draft"}

    # The dashes are one SVG rect, drawn with the theme's dash of 3 and 5; the pill keeps its solid border.
    assert has_element?(
             view,
             ~s{#milestone-1 [data-graph-node="conductor#12"] [data-draft-dash] rect}
           )

    :ok
  end

  defthen ~r/^the Card in Build is Pending: a solid outline in the text color\z/, _, %{view: view} do
    assert state(view, "conductor#13") == {"pending", "Pending"}
    :ok
  end

  defthen ~r/^the running Card is Live: a green outline\z/, _, %{view: view} do
    assert {"running", _pill} = state(view, @a)
    :ok
  end

  # Scenario: Reduced motion shows each change at once

  defgiven ~r/^the browser asks for reduced motion\z/, _, %{clock: clock} do
    {:ok, %{browser: browser(clock)}}
  end

  defwhen ~r/^each change above happens\z/, _, _ do
    :ok
  end

  # One world for each test in turn: C starts, then B merges, then the clock ticks, then the later Delay comes.
  defthen ~r/^nothing slides, rolls, glides or glows, and the page shows the new state at once\z/,
          _,
          %{browser: browser} do
    for test <- @tests, do: spec(browser, test, "progress-motion-reduced")
    :ok
  end

  # The state of a Graph card in the first drawer, and the word of its pill.
  defp state(view, card) do
    doc = LazyHTML.from_fragment(render(view))

    node =
      LazyHTML.query(
        doc,
        ~s{#milestone-1 [data-columns="1"] [data-graph-node="#{card}"] [data-state]}
      )

    assert LazyHTML.attribute(node, "data-state") != [], "#{card} is in the first drawer"

    word =
      node |> LazyHTML.query(".status-pill-label") |> LazyHTML.text() |> String.trim()

    {hd(LazyHTML.attribute(node, "data-state")), word}
  end

  defp ends_turn(card, at),
    do: HookPass.send(card, "Stop", at, %{"last_assistant_message" => "Done for now."})

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
