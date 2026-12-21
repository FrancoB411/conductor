defmodule Conductor.Features.Conductor661Test do
  # dendral/conductor#661: a new Lane card on the Progress page shows as the cards in front of it slide down to reveal
  # it, as item 1 of the approved mockup says (test/visual/designs/progress-motion.html), also when the page connects
  # again after a break, such as the hand-over of a Deploy. Under reduced motion, no card slides.
  #
  # Each scenario records one milestone (Conductor.MilestoneWorld) and runs the Engineers of the world below through the
  # board reconcile and the hooks, as conductor_569_test.exs does. It starts Conductor on a free port
  # (Conductor.MenuBrowser) and runs tests of test/visual/lane_slide.spec.mjs in a real browser. The spec changes the
  # world while the page stays open: each change is one step of Conductor.StepServer, which runs the Elixir function
  # of the step below.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and the browser's LiveView
  # processes and the steps share the sandbox of the database.
  use Cabbage.Feature, async: false, file: "conductor-661.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.Inputs.HookPass
  alias Conductor.MenuBrowser
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StepServer

  @endpoint ConductorWeb.Endpoint

  # The browser steps build the assets and run Playwright, so they may take more than ExUnit's 60 s. A tuple, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(8)}

  # Mon 2026-12-07, 3:00 PM EST: the time of the last Clock Fact when the page opens.
  @now ~U[2026-12-07 20:00:00Z]

  # A runs and stays on top; B runs and has a pull request. Each step "start" starts the next Card of the queue, up to
  # the Engineer limit of 6.
  @a "conductor#41"
  @b "conductor#42"
  @queue ["conductor#43", "conductor#44", "conductor#45", "conductor#46"]

  @milestones [
    {1, "Lanes slide",
     Map.merge(
       %{@a => {true, [], "Build"}, @b => {true, [], "Build"}},
       Map.new(@queue, &{&1, {true, []}})
     )}
  ]

  @spec_file "lane_slide.spec.mjs"
  @new "a new Lane card slides in while the page is connected"
  @new_after_reconnect "a new Lane card slides in after a reconnect"
  @merged_after_reconnect "a merged Lane card is covered after a reconnect"
  @widths ["lane-slide-1440", "lane-slide-390"]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()
    MilestoneWorld.record(@milestones)

    # The clock of the world, the Cards that the step "start" starts in turn, and the Cards that the step "merge" merges
    # in turn: each running Card but A, oldest first.
    world = start_supervised!({Agent, fn -> %{now: @now, queue: @queue, merges: [@b]} end})
    run_world()
    [conn: build_conn(), world: world]
  end

  # A works since 2h; B since 34m, with a pull request whose CI runs.
  defp run_world do
    EngineerRuns.pass(later(@now, -5 * 3600))
    drag_into_build(@a)
    prompt(@a, later(@now, -2 * 3600))
    start_at(@b, later(@now, -34 * 60))
    reconcile()
  end

  defp start_at(card, at) do
    drag_into_build(card)
    prompt(card, at)
    Fake.open_pull_request(card, "commit-#{card}")
    Fake.set_ci(card, "pending")
  end

  defp prompt(card, at), do: HookPass.send(card, "UserPromptSubmit", at, %{"prompt" => "Go on."})

  # Conductor starts the Engineer of the next Card of the queue, at the next minute of the world's clock.
  defp start(world) do
    {card, now} =
      Agent.get_and_update(world, fn %{queue: [card | queue]} = state ->
        now = later(state.now, 60)
        {{card, now}, %{state | now: now, queue: queue, merges: state.merges ++ [card]}}
      end)

    start_at(card, now)
    reconcile()
    EngineerRuns.pass(now)
  end

  # Gitea merges the pull request of the oldest running Card but A: Conductor moves it to Done, and its Lane leaves
  # the stack.
  defp merge(world) do
    {card, now} =
      Agent.get_and_update(world, fn %{merges: [card | merges]} = state ->
        now = later(state.now, 60)
        {{card, now}, %{state | now: now, merges: merges}}
      end)

    Fake.ci_passed(card)
    Fake.owner_merges(card)
    reconcile()
    EngineerRuns.pass(now)
  end

  # Opens Conductor and the step server for the spec.
  defp browser(world) do
    steps = %{"start" => fn -> start(world) end, "merge" => fn -> merge(world) end}
    %{url: MenuBrowser.serve(), env: [{"STEP_URL", StepServer.serve(steps)}]}
  end

  # One project at a time: the tests share one world, and CI runs two Playwright workers, which would run two projects
  # at once (PLAYWRIGHT_WORKERS=2). Each test changes the world and counts the Lane cards.
  defp spec(%{url: url, env: env}, test, projects),
    do: Enum.each(projects, &MenuBrowser.run(@spec_file, url, test, [&1], env))

  # The number of Lane cards that the page shows.
  defp lanes(conn) do
    {:ok, view, _html} = live(conn, "/progress")
    html = loaded(view)
    html |> LazyHTML.from_fragment() |> LazyHTML.query("#lanes-stack > article") |> Enum.count()
  end

  # Scenario: An Engineer starts on a Card

  defgiven ~r/^the Progress page shows two Lane cards\z/, _, %{conn: conn, world: world} do
    assert lanes(conn) == 2
    {:ok, %{browser: browser(world)}}
  end

  defwhen ~r/^a third Card gets an Engineer\z/, _, _ do
    # Each test of the spec runs the step "start" while its page is open, so each width and each way gets a new Card:
    # once while the page is connected, and once while its socket is down, as at the hand-over of a Deploy.
    :ok
  end

  defthen ~r/^the Lane cards in front of the new card slide down\z/, _, %{browser: browser} do
    spec(browser, @new, @widths)
    spec(browser, @new_after_reconnect, @widths)
  end

  defthen ~r/^the new card shows in the space that they leave\z/, _, _ do
    # The spec of the step above checks that the new card takes the old place of the first card that moved.
    :ok
  end

  # Scenario: A Card merges

  defgiven ~r/^the Progress page shows three Lane cards\z/, _, %{conn: conn, world: world} do
    start(world)
    assert lanes(conn) == 3
    {:ok, %{browser: browser(world)}}
  end

  defwhen ~r/^one of them merges\z/, _, _ do
    # The test of the spec merges one Card while the socket of its page is down. The merge while the page is connected
    # has its own test in conductor_569_test.exs.
    :ok
  end

  defthen ~r/^the cards move as item 1 of progress-motion\.html says\z/, _, %{browser: browser} do
    spec(browser, @merged_after_reconnect, @widths)
  end

  # Scenario: The browser asks for reduced motion

  defgiven ~r/^the browser asks for reduced motion\z/, _, %{world: world} do
    {:ok, %{browser: browser(world)}}
  end

  defwhen ~r/^a new Lane card joins\z/, _, _ do
    :ok
  end

  # One world for each test in turn: a Card starts, another Card starts during a reconnect, then a Card merges during a
  # reconnect.
  defthen ~r/^no card slides\z/, _, %{browser: browser} do
    for test <- [@new, @new_after_reconnect, @merged_after_reconnect],
        do: spec(browser, test, ["lane-slide-reduced"])

    :ok
  end

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
