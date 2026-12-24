defmodule Conductor.Runtime.ProgressViewTest do
  @moduledoc """
  What the StateKeeper reads for the Progress page (conductor#182; `StateKeeper.ProgressView`,
  `Queries.Performance.today/1`). The tests read the lanes before the first Clock Fact, and the time in state of a Card
  whose Stop ended. They read a failed read of today's measures (conductor#581), and the Event of a new today Fact
  (conductor#582). A renamed
  table stands in for a table that the StateKeeper cannot read or write.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Events.MeasuresChanged
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.FullRuns
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Runtime.Storage.StopReads
  alias Conductor.Scope
  alias Conductor.StateKeeperReads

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
                read?: true,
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

  # conductor#745: the Progress page says "Loading" while `read?` is false.
  test "with a roadmap in the config, the roadmap is read only after the first Dependencies Fact, also one with no milestone" do
    saved = Application.get_env(:conductor, :roadmap)
    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)
    Application.put_env(:conductor, :roadmap, repo: "conductor", milestone: "Roadmap")
    restart()
    :ok = StateKeeperReads.subscribe_to_events()

    assert {:ok, %{read?: false}} = StateKeeper.roadmap()

    first = %Dependencies{cards: %{}, milestone: %{title: "Roadmap", open: 0, closed: 0}}
    :ok = StateKeeper.update(first)

    assert {:ok, %{read?: true, milestones: milestones}} = StateKeeper.roadmap()
    assert milestones == %{}
    assert_received {:event, %DependenciesChanged{first?: true}}

    # A later change makes no page load again.
    :ok = StateKeeper.update(%{first | milestone: %{title: "Roadmap", open: 0, closed: 1}})
    refute_received {:event, %DependenciesChanged{}}
  end

  test "a Card whose Stop ended works since the end of that Stop", %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
    reconcile()
    StopsPass.run(later(@t0, 60))
    HookPass.send(card, "UserPromptSubmit", later(@t0, 120), %{"prompt" => "Go on."})
    # CI ends the Stop, not the prompt (conductor#747).
    Fake.ci_failed(card)
    reconcile()
    StopsPass.run(later(@t0, 180))

    {:ok, [%Stop{cause: "ci-running", ended_at: %DateTime{} = ended}]} = Stops.of_card(card)
    {:ok, %{lanes: lanes}} = StateKeeper.lanes()

    assert %{cause: nil, words: "working", since: ^ended, seconds: seconds} =
             Enum.find(lanes, &(&1.card == card))

    assert seconds == DateTime.diff(later(@t0, 180), ended)
  end

  # conductor#697: the lanes read no Stop of an ended run.
  test "with the Stops of 1,000 finished Cards, the lanes of three running Cards stay the same and read only the Stops of those Cards" do
    cards = for n <- 1..3, do: "conductor##{60_300 + n}"
    Enum.each(cards, &Fake.add_card/1)
    EngineerRuns.run(cards, @t0, &drag_into_build/1)

    # The first Card has two ended Stops, and the second an open one.
    [first, second, _third] = cards
    for minutes <- [50, 30], do: ended_stop(first, later(@t0, -minutes * 60))
    HookPass.send(second, "Stop", later(@t0, 60), %{"last_assistant_message" => "Done for now."})
    reconcile()
    StopsPass.run(later(@t0, 300))

    before = StateKeeper.lanes()
    assert {:ok, %{lanes: [%{cause: nil}, %{cause: cause}, %{cause: nil}] = lanes}} = before
    assert Enum.map(lanes, & &1.card) == cards and is_binary(cause)

    FullRuns.insert(@t0)
    assert {^before, read} = StopReads.during(&StateKeeper.lanes/0)
    assert Enum.sort(read) == [first, first, second]
  end

  # conductor#582: the Progress page loads again at a new today Fact, so its merged-today count rolls.
  test "a Measures Sensor read with a new today Fact publishes one MeasuresChanged, and the same read again none" do
    StopsPass.run(@t0)
    :ok = StateKeeperReads.subscribe_to_events()

    fact = %MeasureInputs{
      period: "last-24-hours",
      from: ~U[2026-12-06 16:00:00Z],
      to: @t0,
      merges: [%{card: "conductor#1", merged_at: @t0, commit: nil, ci: "success", jobs: %{}}],
      owner_messages: []
    }

    :ok = StateKeeper.update(fact)
    assert_received {:event, %MeasuresChanged{period: "last-24-hours"}}

    :ok = StateKeeper.update(%{fact | to: later(@t0, 60)})
    refute_received {:event, %MeasuresChanged{}}
  end

  test "a failed read of the Stops of today's merged Cards fails today's measures, and the Query calls no GitHost" do
    StopsPass.run(@t0)

    :ok =
      StateKeeper.update(%MeasureInputs{
        period: "last-24-hours",
        from: ~U[2026-12-06 16:00:00Z],
        to: @t0,
        merges: [%{card: "conductor#1", merged_at: @t0, commit: nil, ci: "success", jobs: %{}}],
        owner_messages: :not_measured
      })

    # The Query reads the StateKeeper only: no read of the Git host in any process (conductor#581).
    Mimic.set_mimic_global()
    Mimic.reject(&Fake.merged_since/1)
    Mimic.reject(&Fake.merge_statuses/2)
    assert {:ok, %{period: "last-24-hours", hours: [_ | _]}} = Performance.today(owner())

    Repo.query!("ALTER TABLE stops RENAME TO stops_away")
    log = capture_log(fn -> assert {:error, _reason} = Performance.today(owner()) end)
    Repo.query!("ALTER TABLE stops_away RENAME TO stops")

    assert log =~ "The StateKeeper could not read the Stops of the named Cards"
  end

  test "an Engineer may not read today's measures" do
    assert {:error, _refused} = Performance.today(Scope.for_engineer("conductor#1"))
  end

  defp ended_stop(card, began),
    do:
      Repo.insert!(%Stop{
        card: card,
        cause: "ci-running",
        text: "Pushed. CI runs.",
        began_at: began,
        ended_at: later(began, 300),
        ended_by: "ci-ended"
      })

  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
  end

  defp owner, do: Scope.for_account("the-owner", :owner)

  defp later(time, seconds), do: DateTime.add(time, seconds)
end
