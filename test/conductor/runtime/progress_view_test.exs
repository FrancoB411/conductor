defmodule Conductor.Runtime.ProgressViewTest do
  @moduledoc """
  What the StateKeeper reads for the Progress page (conductor#182; `StateKeeper.ProgressView`,
  `Queries.Performance.weeks/2`): the lanes before the first Clock Fact, the time in state of a Card whose Stop ended,
  a failed save of the burn-down, and a failed read of the measures. A renamed table stands in for a table that the
  StateKeeper cannot read or write.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Scope

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  test "before the first Clock Fact and the first Dependencies Fact the StateKeeper gives no lane and no roadmap",
       %{
         card: card
       } do
    drag_into_build(card)
    restart()

    assert StateKeeper.lanes() == {:ok, %{now: nil, lanes: []}}

    assert StateKeeper.roadmap() ==
             {:ok,
              %{
                milestone: nil,
                titles: %{},
                ready: [],
                one: [],
                more: [],
                cards: %{},
                milestones: %{},
                names: %{},
                graphs: %{},
                other_blockers: %{},
                draft: {"Draft", :not_running},
                done: {"Done", :not_running}
              }}
  end

  test "a Card whose Stop ended works since the end of that Stop", %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    reconcile()
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
    StopsPass.run(later(@t0, 60))
    HookPass.send(card, "UserPromptSubmit", later(@t0, 120), %{"prompt" => "Go on."})
    StopsPass.run(later(@t0, 180))

    {:ok, [%Stop{cause: "ci-running", ended_at: %DateTime{} = ended}]} = Stops.of_card(card)
    {:ok, %{lanes: lanes}} = StateKeeper.lanes()

    assert %{cause: nil, words: "working", since: ^ended, seconds: seconds} =
             Enum.find(lanes, &(&1.card == card))

    assert seconds == DateTime.diff(later(@t0, 180), ended)
  end

  test "a failed save of the burn-down logs the error, and the next Clock Fact saves it" do
    # A fresh StateKeeper: the day of its last count lives in its memory, and an earlier test may have counted this day.
    restart()

    :ok =
      StateKeeper.update(%Dependencies{
        cards: %{"conductor#1" => %{title: "Card 1", blockers: []}},
        milestone: %{title: "Feature parity", open: 1, closed: 2}
      })

    Repo.query!("ALTER TABLE burn_downs RENAME TO burn_downs_away")
    log = capture_log(fn -> StopsPass.run(@t0) end)
    assert log =~ "The StateKeeper could not save the burn-down of 2026-12-07"

    Repo.query!("ALTER TABLE burn_downs_away RENAME TO burn_downs")
    StopsPass.run(later(@t0, 60))

    assert {:ok, [%{day: ~D[2026-12-07], total: 3, closed: 2, open: 1}]} = StateKeeper.burn_down()
  end

  test "a failed read of the newest measures fails the weeks of the page" do
    Repo.query!("ALTER TABLE measures RENAME TO measures_away")

    log = capture_log(fn -> assert {:error, _reason} = Performance.weeks(owner(), 4) end)

    assert log =~ "The StateKeeper could not read the measures"
  end

  test "an older week whose measures cannot be read fails the weeks, not only that week" do
    rows =
      for {period, from} <- [
            {"2026-W48", ~U[2026-11-23 00:00:00Z]},
            {"2026-W49", ~U[2026-11-30 00:00:00Z]}
          ],
          do: %{
            period: period,
            from: from,
            name: "owner_moves",
            value: %{"v" => 1},
            goal: "Reliability",
            target: 0,
            saved_at: DateTime.add(from, 7, :day)
          }

    {2, _rows} = Repo.insert_all(Measure, rows)
    Repo.query!("UPDATE measures SET value = 'not a map' WHERE period = '2026-W48'")

    log = capture_log(fn -> assert {:error, _reason} = Performance.weeks(owner(), 4) end)

    assert log =~ "The StateKeeper could not read the measures"
  end

  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
  end

  defp owner, do: Scope.for_account("the-owner", :owner)

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
