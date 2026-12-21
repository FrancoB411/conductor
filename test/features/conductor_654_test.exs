defmodule Conductor.Features.Conductor654Test do
  # dendral/conductor#654: a Card whose work goes on has an Engineer, or waits in the Build queue for one. When the
  # Engineer's session ends while the work goes on, Conductor starts the Engineer again, within the Engineer limit and
  # in Board order. An Engineer that keeps dying soon after its start gets no new start: the TechLead decides.
  # The scenarios run on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex): the Owner drags each Card into Build, and each step runs one Poller pass, then
  # each Command it picked. The Owner saves the Engineer limit through the API, as the Controls page tells the Owner to.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-654.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [save_settings: 2]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads

  # Mon 2026-12-21, 1:04 AM EST: Conductor comes back after the reboot of the workstation.
  @t0 ~U[2026-12-21 06:04:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()
    Map.put(board, :conn, build_conn())
  end

  # Scenario: The workstation reboots while Engineers run

  defgiven ~r/^three Cards in Build whose Engineers ran before a reboot\z/, _, %{card: a} do
    cards = [a, new_card(), new_card()]
    Enum.each(cards, &drag_into_build/1)
    Fake.set_order("Build", cards)
    pass(10)
    assert Enum.sort(FakeAISession.starts()) == Enum.sort(cards)
    {:ok, %{cards: cards}}
  end

  defgiven ~r/^the Engineer limit is 6\z/, _, %{conn: conn} do
    save(conn, %{"max_running_cards" => 6})
    :ok
  end

  # The reboot ends each session and Conductor itself. The StateKeeper starts with no Card (conductor#545): the board
  # reconcile of the first Poller pass reads them.
  defwhen ~r/^Conductor starts after the reboot\z/, _, %{cards: cards} do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    Enum.each(cards, &FakeAISession.stop/1)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    reconcile()
    pass(20)
    pass(30)
    :ok
  end

  defthen ~r/^Conductor starts the Engineer of each of the three Cards again, in its own clone\z/,
          _,
          %{cards: cards} do
    assert Enum.sort(FakeAISession.starts()) == Enum.sort(cards ++ cards)

    # The test Engineer names each session after its Card, as the AI Session Adapter starts it in the Card's clone.
    assert Enum.sort(FakeAISession.engineers()) ==
             Enum.sort(Enum.map(cards, &FakeAISession.session/1))

    for card <- cards, do: assert(Fake.labels(card) == ["Building"])

    # A later pass starts none again: each Card has its Engineer.
    pass(40)
    assert length(FakeAISession.starts()) == 6
    :ok
  end

  defthen ~r/^the TechLead sends no restart_engineer\z/, _, _context do
    assert jobs("restart_engineer") == []
    :ok
  end

  # Scenario: The limit is full when an Engineer dies

  defgiven ~r/^the Engineer limit is 2 and two other Engineers run\z/, _, %{
    conn: conn,
    card: card
  } do
    save(conn, %{"max_running_cards" => 3})
    [b, c] = [new_card(), new_card()]
    Enum.each([card, b, c], &drag_into_build/1)

    # The Owner keeps the Card at the top of the Build column.
    Fake.set_order("Build", [card, b, c])
    reconcile()
    assert Enum.sort(FakeAISession.starts()) == Enum.sort([card, b, c])

    # A pass of the Engineers Sensor sees the three sessions run.
    pass(5)
    save(conn, %{"max_running_cards" => 2})
    {:ok, %{others: [b, c]}}
  end

  defgiven ~r/^the Engineer of a Card in Build died\z/, _, %{card: card} do
    :ok = FakeAISession.stop(card)
    :ok
  end

  defwhen ~r/^the Poller runs its next pass\z/, _, _context do
    pass(10)
    :ok
  end

  defthen ~r/^the Card waits in the Build queue at its Board place\z/, _, %{card: card} do
    refute FakeAISession.running?(card)
    assert length(FakeAISession.starts()) == 3
    assert StateKeeperReads.stage(card) == :build
    assert %{cause: "engineer-waiting", text: "next"} = open_stop(card)
    :ok
  end

  defthen ~r/^Conductor starts its Engineer again when an Engineer ends\z/, _, %{
    card: card,
    others: [b, _c]
  } do
    :ok = FakeAISession.stop(b)
    pass(20)

    # The Card is at the top of the Build column, so it gets the free place before the Card of the Engineer that ended.
    assert FakeAISession.running?(card)
    refute FakeAISession.running?(b)
    assert FakeAISession.starts() |> Enum.filter(&(&1 == card)) |> length() == 2
    :ok
  end

  # Scenario: An Engineer dies again and again

  # Each session runs for one pass of the Engineers Sensor, then ends, so each end comes within 30 minutes of its
  # start.
  defgiven ~r/^the Engineer of a Card died 3 times within 30 minutes after each start\z/,
           _,
           %{card: card} do
    drag_into_build(card)
    pass(10)

    for n <- 1..3 do
      :ok = FakeAISession.stop(card)
      pass(n * 20)
      assert FakeAISession.running?(card)
      pass(n * 20 + 10)
    end

    assert starts(card) == 4
    :ok
  end

  defwhen ~r/^its session ends again\z/, _, %{card: card} do
    :ok = FakeAISession.stop(card)
    pass(80)
    pass(90)
    :ok
  end

  defthen ~r/^Conductor does not start it again\z/, _, %{card: card} do
    refute FakeAISession.running?(card)
    assert starts(card) == 4
    :ok
  end

  defthen ~r/^the TechLead's to-do list shows the Card as "Engineer keeps dying"\z/, _, %{
    card: card
  } do
    assert %{cause: "engineer-keeps-dying"} = open_stop(card)
    {:ok, items} = StateKeeper.to_do(:tech_lead)
    assert [%{cause: "engineer-keeps-dying"}] = Enum.filter(items, &(&1.card == card))
    assert Conductor.Core.Stops.words("engineer-keeps-dying") == "Engineer keeps dying"
    :ok
  end

  # Scenario: A Card whose work ended

  defgiven ~r/^a Card in Done whose Engineer session ended\z/, _, %{card: card} do
    drag_into_build(card)
    HookPass.send(card, "Stop", @t0, %{})
    pass(10)
    assert FakeAISession.running?(card)

    # The Owner moves the Card into Done: Conductor ends its Engineer.
    Fake.move(card, "Done")
    reconcile()
    pass(20)
    refute FakeAISession.running?(card)
    :ok
  end

  defthen ~r/^Conductor starts no Engineer for it\z/, _, %{card: card} do
    pass(30)
    refute FakeAISession.running?(card)
    assert starts(card) == 1
    :ok
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  # The Owner saves Settings through the API, as the Controls page tells the Owner to.
  defp save(conn, settings) do
    _saved = save_settings(conn, settings)
    :ok
  end

  defp open_stop(card) do
    {:ok, stops} = StateKeeper.stops_of(card)
    Enum.find(stops, &(&1.ended_at == nil))
  end

  defp starts(card), do: FakeAISession.starts() |> Enum.filter(&(&1 == card)) |> length()

  # The jobs of the Command `command` that the job queue holds.
  defp jobs(command),
    do: for(%Oban.Job{args: %{"command" => ^command}} = job <- Repo.all(Oban.Job), do: job)

  # One Poller pass, `seconds` after @t0: the Engineers Sensor and the Clock, then each Command it picked.
  defp pass(seconds) do
    StopsPass.run(DateTime.add(@t0, seconds))
    Oban.drain_queue(queue: :default)
    :ok
  end
end
