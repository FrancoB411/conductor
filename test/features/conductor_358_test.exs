defmodule Conductor.Features.Conductor358Test do
  # dendral/conductor#358: the Progress page shows each to-do item of no Card, and never crashes on one. The scenario
  # gives the StateKeeper a failed Deploy as the check of Deploy does (conductor#213), and runs one Poller pass when
  # the item joins the TechLead's list and one when `ack_within` seconds passed with no read list (conductor#275). The
  # Owner opens the page through the real Endpoint (Phoenix.LiveViewTest), and each Then step finds its value by its
  # element id.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-358.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.BoardActions
  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper

  @endpoint ConductorWeb.Endpoint

  # Tue 2026-12-08, 10:00 AM EST.
  @t0 ~U[2026-12-08 15:00:00Z]

  # A fresh StateKeeper, so no Clock Fact of an earlier test decides when the item joined the TechLead's list. The
  # StateKeeper forgets the failed Deploy at the end, so no later test finds it on a list.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    on_exit(fn -> StateKeeper.update(%DeployFailed{}) end)
    {:ok, _card} = BoardActions.start_board()
    [conn: build_conn()]
  end

  defgiven ~r/^a Deploy of a commit failed at the build step\z/, _, _context do
    commit = "358#{System.unique_integer([:positive])}"

    :ok =
      StateKeeper.update(%DeployFailed{
        commit: commit,
        step: "build",
        error: "mix compile failed with exit 1",
        log_tail: "== Compilation error\n"
      })

    pass(@t0)
    {:ok, %{commit: commit}}
  end

  defgiven ~r/^the TechLead read no to-do list within the time to see it\z/, _, _context do
    pass(DateTime.add(@t0, Application.fetch_env!(:conductor, :ack_within)))
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {:ok, %{opened: live(conn, "/progress")}}
  end

  defthen ~r/^the page loads\z/, _, %{opened: opened} do
    assert {:ok, view, _html} = opened
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^the Owner's to-do list shows "not seen by the TechLead" with the text of the failed Deploy\z/,
          _,
          %{view: view} do
    row = "#owner-to-do #owner-to-do-not-acknowledged"
    assert has_element?(view, row, "not seen by the TechLead")
    assert has_element?(view, row, "The TechLead did not see this: a failed Deploy of Conductor")
    :ok
  end

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end
end
