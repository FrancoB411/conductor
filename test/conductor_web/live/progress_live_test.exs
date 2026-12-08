defmodule ConductorWeb.ProgressLiveTest do
  @moduledoc """
  The Progress page (conductor#182; `ConductorWeb.ProgressLive`) reads again at each Event of the EventBus. A read
  that fails keeps the state it read last on the page and shows the error notice, and the next read that works
  clears it. A renamed `actions` table stands in for a StateKeeper that cannot read the Action log of a lane.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import ExUnit.CaptureLog, only: [capture_log: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.BoardActions
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.Storage.Repo

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  test "a failed read keeps the last lanes and shows the error notice until a read works", %{
    card: card
  } do
    drag_into_build(card)
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go on."})
    StopsPass.run(DateTime.add(@t0, 60))
    lane = "#lane-" <> (card |> String.split("#") |> List.last())

    {:ok, view, _html} = live(build_conn(), "/progress")
    assert has_element?(view, lane)
    refute has_element?(view, "#progress-error")

    Repo.query!("ALTER TABLE actions RENAME TO actions_away")
    log = capture_log(fn -> read_again(view) end)

    assert log =~ "could not read the Action log of #{card}"
    assert has_element?(view, "#progress-error")
    assert has_element?(view, lane)

    Repo.query!("ALTER TABLE actions_away RENAME TO actions")
    read_again(view)

    refute has_element?(view, "#progress-error")
  end

  # An Event of the EventBus, as the page gets it, then the page as it draws it after.
  defp read_again(view) do
    send(view.pid, {:event, :read_again})
    render(view)
  end
end
