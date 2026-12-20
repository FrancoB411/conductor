defmodule ConductorWeb.ProgressLiveTest do
  @moduledoc """
  The Progress page (conductor#182; `ConductorWeb.ProgressLive`) reads again at each Event of the EventBus: when a
  Card's Stop changes, the open page shows the new state with no reload. A read that fails keeps the state it read last
  on the page and shows the error notice, and the next read that works clears it. A renamed `actions` table stands in
  for a StateKeeper that cannot read today's Performance measures. The page shows today's six measures, which the
  StateKeeper computes at each read (conductor#581), in the sections Speed and Reliability (conductor#582).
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
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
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

    # Today's Performance measures read the starts of the merged Cards from the Action log; the Engineer Card reads no
    # Action log (conductor#485).
    :ok = StateKeeper.update(today([%{card: card, merged_at: @t0, ci: "success"}]))
    Repo.query!("ALTER TABLE actions RENAME TO actions_away")
    log = capture_log(fn -> read_again(view) end)

    assert log =~ "could not read the starts of the merged Cards"
    assert has_element?(view, "#progress-error")
    assert has_element?(view, lane)

    Repo.query!("ALTER TABLE actions_away RENAME TO actions")
    read_again(view)

    refute has_element?(view, "#progress-error")
  end

  # The Rule "The Progress page shows today's six measures in two sections" (conductor#581, conductor#582).
  test "the page shows today's six measures in the sections Speed and Reliability, each with its value at the hour of the read and today's chart" do
    # 10:05 AM: the hour of 10 AM has begun.
    StopsPass.run(DateTime.add(@t0, 5 * 60))

    # Two Cards merged at 9:10 AM and 9:20 AM, and one at 9:40 AM, with a red master after the last one.
    merges = [
      %{card: "conductor#1", merged_at: DateTime.add(@t0, -50 * 60), ci: "success"},
      %{card: "conductor#2", merged_at: DateTime.add(@t0, -40 * 60), ci: "success"},
      %{card: "conductor#3", merged_at: DateTime.add(@t0, -20 * 60), ci: "failure"}
    ]

    :ok = StateKeeper.update(today(merges))
    {:ok, view, _html} = live(build_conn(), "/progress")

    assert has_element?(view, "#performance", "today")

    for {section, names} <- [
          {"speed", ~w(cards_merged lead_time ci_wait)},
          {"reliability", ~w(delays change_failure_rate owner_messages_per_card)}
        ],
        name <- names,
        do: assert(has_element?(view, "#performance-#{section} #measure-#{name}[data-measure]"))

    # At 10 AM no Card merged yet in its hour; since midnight, 1 of the 3 merges left master red.
    assert has_element?(view, "#measure-cards_merged-value", "0")
    assert has_element?(view, "#measure-change_failure_rate-value", "33")
    # No Card has a start in the Action log: its lead time is not measured.
    assert has_element?(view, "#measure-lead_time-value", "not measured")

    # Each hour from midnight is one tick of the chart: 11 hours, from 0 AM to 10 AM. The page head counts the 3 merges.
    doc = LazyHTML.from_fragment(render(element(view, "#measure-cards_merged-chart")))
    assert doc |> LazyHTML.query("[data-tick]") |> Enum.count() == 11
    assert has_element?(view, "#merged-today", "3")
  end

  # The today Fact that the Measures Sensor sends at @t0: the Owner's day from midnight, with `merges`.
  defp today(merges),
    do: %MeasureInputs{
      period: "2026-12-07",
      from: ~U[2026-12-07 05:00:00Z],
      to: @t0,
      merges: merges,
      owner_messages: []
    }

  # An Event of the EventBus, as the page gets it, then the page as it draws it after.
  defp read_again(view) do
    send(view.pid, {:event, :read_again})
    render(view)
  end
end
