defmodule Conductor.Features.Conductor600Test do
  # dendral/conductor#600: the Stop Rules read a Fact that the Card's newest write made old. An Engineer's push gave a
  # "CI failed" item from the red CI of the old commit (conductor#592), the end of a passed code review gave a
  # merge-not-run Delay from the old review (conductor#569), and a green Card that master left behind got
  # conductor-error before the next Build queue named its place. Now a Fact that the StateKeeper did not read since the
  # Card's newest write is unknown: the Card keeps its open Stop and starts none until the next read.
  # Each scenario drives one Card through the test GitHost (test/support/adapters/git_host/fake.ex), the test Engineer,
  # the test Reviewer and the Clock, as the test of conductor#491 does. Step patterns end with \z, never a dollar sign:
  # Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-600.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [clock_fact: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads

  @t0 ~U[2026-12-19 15:00:00Z]

  # The merge budget before 20 merges exist: 10 minutes after the green CI.
  @merge_budget 600

  # The acting budget (config :conductor, Conductor.Core.Stops): a Card that waits on Conductor's next Command gets
  # conductor-error past it.
  @acting_budget 600

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeReviewer)
    BoardActions.start_board()
  end

  # Scenario: The Engineer pushes a fix after a red CI

  defgiven ~r/^CI ended red on the old commit of Card A\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)

    # The Engineer works on a fix while the GitHost Sensor reads the red CI: a working Engineer has no Stop.
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Fix the red CI."})
    reconcile()
    assert StateKeeperReads.walk(card).check == CIGreen
    StopsPass.run(later(10))
    assert causes(card) == []
    :ok
  end

  defgiven ~r/^the Engineer of Card A pushes a new commit\z/, _, %{card: card} do
    Fake.push(card, "commit-2")
    HookPass.send(card, "Stop", later(20), %{"last_assistant_message" => "Pushed the fix."})
    :ok
  end

  defwhen ~r/^the StateKeeper gives the Stops before its next read of Card A\z/, _, context do
    at = if context[:reviewed?], do: 10 + @merge_budget, else: 20
    StopsPass.run(later(at + 5))
    StopsPass.run(later(at + 10))
    :ok
  end

  defthen ~r/^the StateKeeper gives Card A no ci-failed Stop\z/, _, %{card: card} do
    assert causes(card) == []
    :ok
  end

  # Scenario: The code review passes

  # Since conductor#630 the code review runs in Build, right after the green CI, so the Card waits in Build for its
  # review. The read picks the review, and the next step runs it.
  defgiven ~r/^CI ended green on Card A, before its code review\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    Fake.ci_passed(card)
    :ok = BoardActions.read_column(card)
    :ok = GitHost.read(card)
    assert %{stage: :build, fix: :review_code} = StateKeeperReads.walk(card)

    # The Clock Fact when the StateKeeper sees the green CI.
    StopsPass.run(later(10))
    assert causes(card) == []
    :ok
  end

  defgiven ~r/^Conductor ends the code review of Card A with a pass\z/, _, %{card: card} do
    # The review ends 5 seconds before the merge budget runs out, and the next read of the Card comes after it, as on
    # conductor#569.
    clock_fact(later(10 + @merge_budget - 5))
    # The review that the walk picked runs now.
    Oban.drain_queue(queue: :default)
    assert length(FakeReviewer.calls(card)) == 1
    {:ok, %{reviewed?: true}}
  end

  defthen ~r/^the StateKeeper gives Card A no merge-not-run Stop\z/, _, %{card: card} do
    refute "merge-not-run" in causes(card)
    :ok
  end

  defthen ~r/^Conductor sends no Delay for Card A\z/, _, %{card: card} do
    assert delays(card) == []
    :ok
  end

  # Scenario: Master moves past a green Card

  defgiven ~r/^CI ended green on Card A, and Conductor merges Card B into master\z/, _, %{
    card: card
  } do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    reconcile()

    # CI passes, and Conductor merges Card B. The test GitHost holds no master: the merge shows on Card A as the newest
    # master that its branch lacks. Only the GitHost Sensor reads Card A, as between two Build queue Events.
    Fake.ci_passed(card)
    Agent.update(Fake, &put_in(&1, [card, :pull_request, :behind], "master-1"))
    clock_fact(later(10))
    :ok = GitHost.read(card)

    # The code review runs before the branch update, and the next read finds its Pass (conductor#630).
    Oban.drain_queue(queue: :default)
    :ok = GitHost.read(card)
    assert StateKeeperReads.walk(card).check == MasterCurrent
    :ok
  end

  defwhen ~r/^the StateKeeper gives the Stops before the next Build queue Event\z/, _, _context do
    # A Clock Fact with no Engineers Fact before it, so no Build queue Event names Card A's place.
    clock_fact(later(@acting_budget + 60))
    :ok
  end

  defthen ~r/^the StateKeeper gives Card A no conductor-error Stop\z/, _, %{card: card} do
    refute "conductor-error" in causes(card)
    :ok
  end

  # Scenario: The next read shows a red CI

  defgiven ~r/^the Engineer of Card A pushed a new commit, and CI ended red on it\z/,
           _,
           %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Fix the red CI."})
    reconcile()

    Fake.push(card, "commit-2")
    HookPass.send(card, "Stop", later(20), %{"last_assistant_message" => "Pushed the fix."})
    Fake.ci_failed(card)
    StopsPass.run(later(25))
    assert causes(card) == []
    :ok
  end

  defwhen ~r/^the StateKeeper reads Card A\z/, _, _context do
    reconcile()
    StopsPass.run(later(30))
    :ok
  end

  defthen ~r/^the StateKeeper gives Card A a ci-failed Stop\z/, _, %{card: card} do
    assert causes(card) == ["ci-failed"]
    :ok
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)

  # The Cause of each Stop of `card`, the oldest first.
  defp causes(card) do
    {:ok, stops} = Stops.of_card(card)
    Enum.map(stops, & &1.cause)
  end

  # The report_delay jobs of `card` that Oban holds: each one sends a Delay to the Owner.
  defp delays(card),
    do:
      Enum.filter(
        Repo.all(Oban.Job),
        &(&1.args["card"] == card and &1.args["command"] == "report_delay")
      )
end
