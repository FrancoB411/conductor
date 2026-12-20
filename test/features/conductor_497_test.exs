defmodule Conductor.Features.Conductor497Test do
  # dendral/conductor#497: the tray under the top Lane card always names the milestone of that card, also after the
  # page's socket reconnects. The server owns the card on top: a press patches `?top=<card>` into the URL, so a
  # reconnect or a reload mounts the page with the same card on top, and the browser's quick move of `data-top` is no
  # sticky JS command, so the next render of the server always wins.
  #
  # The first two scenarios record two milestones (Conductor.MilestoneWorld), run an Engineer on a Card of each
  # (Conductor.Inputs.EngineerRuns), and open the page through the real Endpoint (Phoenix.LiveViewTest). A reconnect is
  # a new mount at the page's URL, as the browser's rejoin after a deploy is. The e2e scenario starts Conductor on a
  # free port (Conductor.MenuBrowser) and runs test/visual/progress_top.spec.mjs in a real browser, which presses the
  # card and reconnects the socket itself.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and the browser's LiveView
  # processes share the sandbox of the database.
  use Cabbage.Feature, async: false, file: "conductor-497.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.MenuBrowser
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.ProgressRows

  @endpoint ConductorWeb.Endpoint

  # The browser step builds the assets and runs Playwright, so it may take more than ExUnit's 60 s. A tuple, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  # The two Cards of the Owner's phone at 10:09 PM: alton-atland-site#30 of milestone 1, and Dendral-Platform#893 of
  # another milestone, which comes on top when the page loads, as the lower Card in the order of the stack.
  @pressed "alton-atland-site#30"
  @other "Dendral-Platform#893"
  @first "Alton Atland Films: first submission fees"
  @second "See all commands in dendral CLI"

  @milestones [
    {1, @first, %{@pressed => {true, []}}},
    {3, @second, %{@other => {true, []}}}
  ]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()
    MilestoneWorld.record(@milestones)
    EngineerRuns.run([@pressed, @other], @t0, &drag_into_build/1)
    [conn: build_conn()]
  end

  # Scenario: The page reconnects after a press

  defgiven ~r/^Franco pressed alton-atland-site#30 to bring it on top\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert top(view) == {@other, "Milestone 2: #{@second}"}, "another card is on top at load"
    {:ok, %{path: press(view, @pressed)}}
  end

  defwhen ~r/^the page's socket reconnects\z/, _, %{conn: conn, path: path} do
    {:ok, view, _html} = live(conn, path)
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^alton-atland-site#30 stays on top\z/, _, %{view: view} do
    assert elem(top(view), 0) == @pressed
    :ok
  end

  defthen ~r/^its tray names milestone 1, "Alton Atland Films: first submission fees"\z/,
          _,
          %{view: view} do
    assert elem(top(view), 1) == "Milestone 1: #{@first}"
    :ok
  end

  # Scenario: The card on top ends

  defgiven ~r/^the card on top leaves the stack\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    _path = press(view, @pressed)
    assert elem(top(view), 0) == @pressed

    # The Owner drags the Card back to Draft: its Engineer stops, and its Lane leaves the stack.
    Fake.move(@pressed, "Draft")
    reconcile()
    EngineerRuns.pass(DateTime.add(@t0, 6 * 60))
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defwhen ~r/^the page updates\z/, _, %{view: view} do
    {:ok, %{doc: LazyHTML.from_fragment(render(view)), view: view}}
  end

  defthen ~r/^the next card comes on top in the browser and on the server, and the tray names its milestone\z/,
          _,
          %{doc: doc, view: view} do
    refute has_element?(view, "#lanes-stack-#{ProgressRows.dom(@pressed)}")
    assert top(view) == {@other, "Milestone 2: #{@second}"}

    # The browser draws `data-top` only from the render of the server: a press moves it with a DOM event, never with a
    # sticky JS command, which LiveView applies again over each later render (`set_attr`, `remove_attr`).
    for click <- doc |> LazyHTML.query("#lanes-stack button") |> LazyHTML.attribute("phx-click") do
      ops = click |> Jason.decode!() |> Enum.map(&hd/1)
      assert "dispatch" in ops
      assert ops -- ["remove_attr", "set_attr", "toggle_attr"] == ops, "a sticky op: #{click}"
    end

    :ok
  end

  # Scenario: The browser shows the card of the tray after a reconnect (tagged e2e: a real browser runs the page)

  defgiven ~r/^Franco opens the Progress page in a real browser at 1440 and 390 px wide\z/,
           _,
           _ do
    {:ok, %{url: MenuBrowser.serve()}}
  end

  defwhen ~r/^Franco presses alton-atland-site#30, and the page's socket reconnects, and then the page loads again\z/,
          _,
          _ do
    :ok
  end

  defthen ~r/^each time the one card with data-top and the tray name alton-atland-site#30 and milestone 1\z/,
          _,
          %{url: url} do
    projects = ["progress-top-1440", "progress-top-390"]
    MenuBrowser.run("progress_top.spec.mjs", url, "the tray names the card on top", projects)
    MenuBrowser.run("progress_top.spec.mjs", url, "the server picks the card on top", projects)
  end

  # Presses the strip of `card`: the page patches its URL. The path of the patch, such as
  # "/progress?top=alton-atland-site%2330".
  defp press(view, card) do
    view
    |> element("#lanes-stack-#{ProgressRows.dom(card)} button")
    |> render_click()

    path = assert_patch(view)
    assert path == "/progress?" <> URI.encode_query(top: card)
    path
  end

  # The card on top, by its whole number (as its element id names it), and the text of the tray's link.
  defp top(view) do
    doc = LazyHTML.from_fragment(render(view))
    tops = doc |> LazyHTML.query("#lanes-stack > article[data-top]") |> LazyHTML.attribute("id")
    assert length(tops) == 1, "one card is on top"

    number =
      Enum.find(
        [@pressed, @other],
        &(tops == ["lanes-stack-#{ProgressRows.dom(&1)}"])
      )

    link = doc |> LazyHTML.query("[data-tray] a[data-milestone-link]") |> LazyHTML.text()
    {number, link |> String.trim() |> String.trim_trailing("›") |> String.trim()}
  end
end
