defmodule ConductorWeb.ProgressTopTest do
  @moduledoc """
  The check of the rule "the tray names the milestone of the card on top" (conductor#497;
  guides/architecture/ui-and-operations.md, section 2, the dependency tray). The test presses a Lane card of the Progress
  page, reconnects at the page's URL, as the browser's rejoin after a deploy does, and reads the card on top and its
  tray. Before conductor#497 the page forgot the press at a reconnect, and the tray named the milestone of another card.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.BoardActions
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.ProgressRows

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # A new StateKeeper: no Lane of an earlier test stays in the stack.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()

    MilestoneWorld.record([
      {1, "First fees", %{"site#30" => {true, []}}},
      {2, "All commands", %{"cli#893" => {true, []}}}
    ])

    EngineerRuns.run(["site#30", "cli#893"], @t0, &drag_into_build/1)
  end

  test "a press keeps its card on top across a reconnect, and the tray names the milestone of that card" do
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)
    assert on_top(view) == {"cli#893", "Milestone 2: All commands"}

    view |> element("#lanes-stack-#{ProgressRows.dom("site#30")} button") |> render_click()
    assert on_top(view) == {"site#30", "Milestone 1: First fees"}

    {:ok, again, _html} = live(build_conn(), assert_patch(view))
    _html = loaded(again)
    assert on_top(again) == {"site#30", "Milestone 1: First fees"}
  end

  test "a URL that names a Card with no running Engineer puts the first card on top, with its own tray" do
    {:ok, view, _html} = live(build_conn(), "/progress?top=site%2399")
    _html = loaded(view)
    assert on_top(view) == {"cli#893", "Milestone 2: All commands"}
  end

  # The one card on top, by its Card, and the text of the tray under it.
  defp on_top(view) do
    doc = LazyHTML.from_fragment(render(view))
    ids = doc |> LazyHTML.query("#lanes-stack > article[data-top]") |> LazyHTML.attribute("id")
    assert length(ids) == 1, "one card is on top"
    card = Enum.find(["site#30", "cli#893"], &(ids == ["lanes-stack-" <> ProgressRows.dom(&1)]))
    tray = doc |> LazyHTML.query("[data-tray] a[data-milestone-link]") |> LazyHTML.text()
    {card, tray |> String.trim() |> String.trim_trailing("›") |> String.trim()}
  end
end
