defmodule Conductor.Features.Conductor465Test do
  # dendral/conductor#465: the dependency tray of the Progress page shows the picked Card's own milestone and the links
  # of the open Cards on the Board, in every repo of the organization, and the top bar stays above the open Card and its
  # tray when the page scrolls.
  # The real GitHost Sensor reads the Fake GitHost (`Sensors.GitHost.read_dependencies/0`), the Engineer of each picked
  # Card runs through its hooks, and the Owner opens the page through the real Endpoint (Phoenix.LiveViewTest), as in
  # test/features/conductor_427_test.exs. The scroll scenario opens the saved Progress page in the pinned browser
  # (test/visual/progress.spec.mjs, the test "progress scrolled").
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and the steps name the
  # roadmap milestone in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-465.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.ProgressPages

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-14, 10:00 AM EST.
  @t0 ~U[2026-12-14 15:00:00Z]

  @visual Path.expand("../visual", __DIR__)

  @platform "Dendral-Platform"
  @milestone "Franco reaches everything from anywhere"

  # Dendral-Platform#802 and the four Cards that wait on it, as Gitea held them on 2026-12-14.
  @picked "Dendral-Platform#802"
  @waiters ~w(Dendral-Platform#804 Dendral-Platform#805 Dendral-Platform#806 Dendral-Platform#807)

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()

    # The roadmap milestone of the config is another milestone of another repo: the tray of a Card outside it still
    # shows the Card's own milestone and links.
    saved = Application.get_env(:conductor, :roadmap)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Feature parity",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)
    [conn: build_conn()]
  end

  # Scenario: A Card of another repo shows its links

  defgiven ~r/^Dendral-Platform#804 waits on Dendral-Platform#802\z/, _, _ do
    platform_cards()
    :ok
  end

  defwhen ~r/^Franco opens #802 on the Progress page\z/, _, %{conn: conn} do
    {:ok, %{doc: open(conn, [@picked])}}
  end

  defthen ~r/^its tray shows #804 among the Cards that wait on it\z/, _, %{doc: doc} do
    assert side(doc, "waits-on") == []
    assert side(doc, "waited-by") == ~w(#804 #805 #806 #807)
    refute LazyHTML.text(tray(doc)) =~ "No dependencies"
    :ok
  end

  # Scenario: A Card shows its own milestone

  defgiven ~r/^Dendral-Platform#802 is in the milestone "Franco reaches everything from anywhere"\z/,
           _,
           _ do
    platform_cards()
    # Three more Cards of the milestone are closed: 3 of 8 closed.
    for n <- 810..812 do
      card = "#{@platform}##{n}"
      Fake.add_card(card)
      Fake.put_milestone(card, 12)
      Fake.close(card)
    end

    :ok
  end

  defwhen ~r/^Franco opens #802\z/, _, %{conn: conn} do
    {:ok, %{doc: open(conn, [@picked])}}
  end

  defthen ~r/^its tray names that milestone with its count and link\z/, _, %{doc: doc} do
    [link] = doc |> tray() |> LazyHTML.query("a[data-milestone-link]") |> Enum.to_list()
    assert String.trim(LazyHTML.text(link)) == @milestone
    assert LazyHTML.attribute(link, "href") == ["/#{@platform}/milestone/12"]

    # The count of the milestone, and the one Card of it that an Engineer works on.
    assert doc |> tray() |> LazyHTML.query("[data-milestone-count]") |> LazyHTML.text() =~
             "3 of 8 closed · 1 running"

    refute LazyHTML.text(tray(doc)) =~ "Feature parity"
    :ok
  end

  # Scenario: The top bar stays on top (tagged e2e: a real browser draws the page)

  defgiven ~r/^an open Card with its tray on the Progress page\z/, _, _ do
    # The state "short" of the page's design: four Lane cards, the tray of the top one under them.
    %{read: read} = Enum.find(ProgressPages.states(), &(&1.state == "short"))
    assert read.lanes != []
    :ok
  end

  defwhen ~r/^Franco scrolls the page down\z/, _, _ do
    Mix.Task.rerun("tailwind", ["conductor"])
    ProgressPages.save()

    # The test "progress scrolled" scrolls the page until the top Lane card and the tray pass under the top bar.
    {output, status} =
      System.cmd(
        "npx",
        [
          "playwright",
          "test",
          "progress.spec.mjs",
          "--grep",
          "progress scrolled",
          "--project=progress-1440",
          "--project=progress-390"
        ],
        cd: @visual,
        stderr_to_stdout: true
      )

    {:ok, %{output: output, status: status}}
  end

  defthen ~r/^the top bar covers the Card and the tray, and nothing paints over it\z/, _, %{
    output: output,
    status: status
  } do
    # At each width the browser finds the top bar at each point of it, and its picture matches its baseline.
    assert status == 0, output
    assert output =~ "2 passed", output
    :ok
  end

  # Scenario: A link across repos shows

  defgiven ~r/^a Card of one repo waits on a Card of another repo\z/, _, _ do
    Fake.add_card(@picked)
    Fake.add_card("conductor#4650")
    :ok
  end

  defwhen ~r/^Franco opens either Card\z/, _, %{conn: conn} do
    # The TechLead links the two Cards after both Engineers started: a Card that waits on an open Card gets no Engineer
    # (NoBlockers), so only a link made later gives both Cards a Lane.
    link = fn -> Fake.link_blocker("conductor#4650", @picked) end
    {:ok, view, _html} = live(conn, run(["conductor#4650", @picked], link))

    # The Lane card with the lowest Card is on top first; a press on the other one's strip brings it to the top.
    first = LazyHTML.from_fragment(render(view))
    view |> element("#lanes-stack-conductor-4650 > button") |> render_click()
    {:ok, %{first: first, second: LazyHTML.from_fragment(render(view))}}
  end

  defthen ~r/^the tray shows the link, each Card with its repo\z/, _, %{
    first: first,
    second: second
  } do
    assert center(first) =~ "Dendral-Platform#802"
    assert side(first, "waited-by") == ["conductor#4650"]

    assert center(second) =~ "conductor#4650"
    assert side(second, "waits-on") == ["Dendral-Platform#802"]
    :ok
  end

  # Dendral-Platform#802 and the four Cards that wait on it, all in the milestone, on the Board in Draft.
  defp platform_cards do
    for card <- [@picked | @waiters], do: Fake.add_card(card)
    Fake.add_milestone(@platform, 12, "", [@picked | @waiters])
    Fake.name_milestone(@platform, 12, @milestone)
    for waiter <- @waiters, do: Fake.link_blocker(waiter, @picked)
  end

  # Engineers run on `cards`, the GitHost Sensor reads the dependencies, and Franco opens the Progress page.
  defp open(conn, cards) do
    {:ok, view, _html} = live(conn, run(cards))
    LazyHTML.from_fragment(render(view))
  end

  # An Engineer runs on each of `cards`, then `later` changes the GitHost, then the GitHost Sensor reads and one Poller
  # pass of the Stops runs at 5 minutes. Gives the path of the Progress page.
  defp run(cards, later \\ fn -> :ok end) do
    pass(DateTime.add(@t0, -60))

    for card <- cards do
      drag_into_build(card)
      HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go on."})
    end

    later.()

    :ok = Sensors.GitHost.read_dependencies()
    pass(DateTime.add(@t0, 5 * 60))
    "/progress"
  end

  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp tray(doc) do
    tray = LazyHTML.query(doc, "[data-tray]")
    assert [_one] = Enum.to_list(tray), "the page draws one tray"
    tray
  end

  defp center(doc), do: doc |> tray() |> LazyHTML.query("[data-graph=center]") |> LazyHTML.text()

  # The Card names of one side of the tray: "waits-on", left of the picked Card, or "waited-by", right of it.
  defp side(doc, side),
    do:
      doc
      |> tray()
      |> LazyHTML.query("[data-graph=#{side}] span.font-mono")
      |> Enum.map(&String.trim(LazyHTML.text(&1)))
end
