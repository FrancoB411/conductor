defmodule Conductor.Features.Conductor496Test do
  # dendral/conductor#496: the short moments between Conductor's Commands name their waiter. Before it, a Card whose
  # Engineer had just started, whose branch Conductor had just updated, or that had just moved into Build fell to
  # no-reason, or to a conductor-error Stop at once. The steps drive one Card through the test GitHost
  # (test/support/adapters/git_host/fake.ex), the test Engineer and the Clock, as conductor#492 does. A step that sends
  # only a Clock Fact (`clock/1`) models the gap before the Engineers Sensor reads again: in production the Clock Fact
  # comes each second, and the Engineers Sensor less often.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-496.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [clock_fact: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StartJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads

  @t0 ~U[2026-12-17 03:22:23Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: An Engineer has just started

  defgiven ~r/^Conductor ran start_engineer for a Card in Build, and the Command is done\z/,
           _,
           %{card: card} do
    # The Action log writes each run at the time of the last Clock Fact: the start is done at @t0.
    StopsPass.run(@t0)
    drag_into_build(card)
    assert card in FakeAISession.starts()
    assert %{command: "start_engineer", result: "done"} = last_action(card)
    # The start budget runs from the time that Oban queued the start (conductor#533).
    :ok = StartJobs.queued_at(card, @t0)
    :ok
  end

  defgiven ~r/^the Engineer has posted no status yet\z/, _, %{card: card} do
    # The gap of Dendral-Platform#896: an Engineers Fact after the start sees the done start, but the new session is
    # not up yet, so the Fact names no Engineer of the Card. The test Engineer hides the session for that read.
    FakeAISession.stop(card)
    :ok = Engineers.read_all()
    assert StateKeeperReads.session(card) == nil
    :ok
  end

  defwhen ~r/^Conductor reads the Card\z/, _, %{card: _card} = state do
    for seconds <- reads(state), do: clock(later(@t0, seconds))
    :ok
  end

  defthen ~r/^the Card waits on its Engineer, and it gets no no-reason Stop\z/,
          _,
          %{card: card} do
    # Within the start budget the Engineer starts: no Stop. Past it, the Engineer's own Stop.
    assert causes(card) == []
    clock(later(@t0, 6 * 60))
    over = later(@t0, 5 * 60)
    assert %Stop{cause: "engineer-not-started", began_at: ^over} = open_stop(card)
    assert causes(card) == ["engineer-not-started"]
    :ok
  end

  # Scenario: A branch update has just finished

  defgiven ~r/^Conductor ran update_branch for a Card, and the Command is done\z/,
           _,
           %{card: card} do
    # The step cancels the merge, so no merge of Conductor runs in the scenario (conductor#652).
    in_review(card)
    clock(later(@t0, 60))

    # The test GitHost holds no master, so it updates no branch: the run goes into the Action log as
    # ObanUniqueJob.Log writes the run of a branch update that is done.
    :ok =
      StateKeeper.log_action(%{
        card: card,
        command: "update_branch",
        reason: "A test of conductor#496 runs it.",
        result: "done",
        fingerprint: "commit-1",
        args: %{"card" => card, "command" => "update_branch", "head" => "commit-1"}
      })

    {:ok, %{update: :branch}}
  end

  defgiven ~r/^CI has reported nothing on the new head commit\z/, _, %{card: card} do
    # The update is a new merge commit, and Gitea has no status of it yet: its combined CI is nil.
    Fake.push(card, "commit-2")
    Fake.set_ci(card, nil)
    reconcile()
    assert StateKeeperReads.facts(card).pull_request.ci == nil
    :ok
  end

  defthen ~r/^the Card waits on CI, and it gets no no-reason Stop\z/, _, %{card: card} do
    assert %Stop{cause: "ci-running"} = open_stop(card)
    assert causes(card) -- ["no-reason", "conductor-error"] == causes(card)
    :ok
  end

  # Scenario: A Card has just moved into Build

  defgiven ~r/^the Owner's grant moved a Card into Build\z/, _, %{card: card} do
    # As alton-atland-site#32: the Card's Engineer ran in an earlier Build and ended, and the Card went back to Draft.
    # ObanUniqueJob keeps that start, so the Build queue neither holds the Card nor starts its Engineer at once.
    StopsPass.run(later(@t0, -3600))
    drag_into_build(card)
    FakeAISession.stop(card)
    Fake.move(card, "Draft")
    reconcile()
    assert StateKeeperReads.stage(card) == :draft
    StopsPass.run(@t0)

    :ok = CommandJobs.grant_into_build(card)
    assert StateKeeperReads.stage(card) == :build
    assert %{command: "move_into_build", result: "done", at: @t0} = last_action(card)
    {:ok, %{move: :build}}
  end

  defgiven ~r/^Conductor has not started its Engineer yet\z/, _, %{card: card} do
    refute FakeAISession.running?(card)
    refute Enum.any?(Repo.all(Oban.Job), &start_waits?(&1, card))
    :ok
  end

  defthen ~r/^the Card waits on Conductor to start its Engineer, and it gets no Stop\z/,
          _,
          %{card: card} do
    assert causes(card) == []
    :ok
  end

  defthen ~r/^the no-Rule fallback opens a conductor-error Stop only after 10 minutes with no Command\z/,
          _,
          %{card: card} do
    clock(later(@t0, 9 * 60 + 59))
    assert causes(card) == []

    # The GitHost Sensor reads the same Card after the move, so its Facts are no longer old (conductor#600).
    :ok = StateKeeper.update(StateKeeperReads.facts(card).card)

    clock(later(@t0, 10 * 60 + 5))
    over = later(@t0, 10 * 60)
    assert %Stop{cause: "conductor-error", began_at: ^over, text: text} = open_stop(card)
    # The text names the real time of the last Command, not a time that did not pass.
    assert text =~ "`move_into_build`"
    assert text =~ Conductor.Core.OwnerTime.format(@t0)
    :ok
  end

  # The seconds after @t0 of the Clock Facts that read the Card in each scenario: the gap of alton-atland-site#32
  # lasted 5 seconds; a start and a branch update last minutes.
  defp reads(%{move: :build}), do: [5, 60, 4 * 60]
  defp reads(%{update: :branch}), do: [2 * 60, 4 * 60, 12 * 60]
  defp reads(_start), do: [5, 60, 4 * 60]

  # The Card goes into Review with green CI and a passed code review, and its Engineer ends its turn, as conductor#492
  # does.
  defp in_review(card) do
    StopsPass.run(@t0)
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "PR open."})
    Fake.ci_passed(card)

    # The first reconcile runs the code review of the green commit, and the next reads its Pass: the review comes
    # before Review (conductor#630). The test Reviewer passes every pull request.
    reconcile()
    reconcile_holding_merge(card)
    assert StateKeeperReads.stage(card) == :review
    StopsPass.run(later(@t0, 10))
  end

  # A Clock Fact alone, with no read of the Engineers Sensor before it.
  defp clock(now), do: clock_fact(now)

  # A start of the Engineer of `card` that Oban has still to run.
  defp start_waits?(%Oban.Job{args: args, state: state}, card),
    do: args["card"] == card and args["command"] == "start_engineer" and state != "completed"

  defp last_action(card) do
    {:ok, actions} = StateKeeper.actions_of(card)
    List.last(actions)
  end

  defp all_stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp causes(card), do: for(stop <- all_stops(card), do: stop.cause)
  defp open_stop(card), do: Enum.find(all_stops(card), &(&1.ended_at == nil))

  defp later(time, seconds), do: DateTime.add(time, seconds)

  # The board reconcile, with each merge of `card` cancelled before ObanUniqueJob runs it: the Card stays in Review
  # with no merge (conductor#652).
  defp reconcile_holding_merge(card) do
    :ok = Board.read_all()
    :ok = CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    :ok
  end
end
