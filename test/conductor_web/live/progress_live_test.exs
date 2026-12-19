defmodule ConductorWeb.ProgressLiveTest do
  @moduledoc """
  The Progress page (conductor#182; `ConductorWeb.ProgressLive`) reads again at each Event of the EventBus: when a
  Card's Stop changes, the open page shows the new state with no reload. A read that fails keeps the state it read last
  on the page and shows the error notice, and the next read that works clears it. A renamed `measures` table stands in
  for a StateKeeper that cannot read the Performance measures.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import ExUnit.CaptureLog, only: [capture_log: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.Storage.Repo

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # The Stop on CI shows after 2 minutes and ends at the next prompt. The StateKeeper publishes each StopChanged Event
  # on the EventBus, and the page that the Owner opened once draws each new state: no second `live/2`.
  test "the open page shows the new state of a lane when the Card's Stop changes, with no reload",
       %{card: card} do
    StopsPass.run(DateTime.add(@t0, -60))
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
    reconcile()
    StopsPass.run(DateTime.add(@t0, 60))
    lane = "#lanes-stack-" <> String.replace(card, "#", "-")

    :ok = EventBus.subscribe()
    {:ok, view, _html} = live(build_conn(), "/progress")
    assert has_element?(view, lane <> "-pill", "CI")
    assert has_element?(view, lane <> "-time", "1m")

    StopsPass.run(DateTime.add(@t0, 3 * 60))
    assert_receive {:event, %StopChanged{card: ^card, change: :shown}}
    assert has_element?(view, lane <> "-pill", "CI")
    assert has_element?(view, lane <> "-time", "3m")

    HookPass.send(card, "UserPromptSubmit", DateTime.add(@t0, 4 * 60), %{"prompt" => "Go on."})
    StopsPass.run(DateTime.add(@t0, 5 * 60))
    assert_receive {:event, %StopChanged{card: ^card, change: :ended}}
    assert has_element?(view, lane <> "-pill", "Working")
    assert has_element?(view, lane <> "-time", "5m")
  end

  test "a failed read keeps the last lanes and shows the error notice until a read works", %{
    card: card
  } do
    drag_into_build(card)
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go on."})
    StopsPass.run(DateTime.add(@t0, 60))
    lane = "#lanes-stack-" <> String.replace(card, "#", "-")

    {:ok, view, _html} = live(build_conn(), "/progress")
    assert has_element?(view, lane)
    refute has_element?(view, "#progress-error")

    # A press for a Card whose Engineer no longer runs changes nothing: the card on top stays on top.
    render_hook(view, "pick", %{"card" => "conductor-999999"})
    assert has_element?(view, lane <> "[data-top]")

    # The page reads the Performance measures from their table; the Engineer Card reads no Action log (conductor#485).
    Repo.query!("ALTER TABLE measures RENAME TO measures_away")
    log = capture_log(fn -> read_again(view) end)

    assert log =~ "could not read the measures"
    assert has_element?(view, "#progress-error")
    assert has_element?(view, lane)

    Repo.query!("ALTER TABLE measures_away RENAME TO measures")
    read_again(view)

    refute has_element?(view, "#progress-error")
  end

  # An Event of the EventBus, as the page gets it, then the page as it draws it after.
  defp read_again(view) do
    send(view.pid, {:event, :read_again})
    render(view)
  end
end
