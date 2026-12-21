defmodule Conductor.Features.Conductor66Test do
  # dendral/conductor#66: when CI ends red on a Card's pull request, Conductor tells the Card's Engineer once, by a
  # prompt that names the red commit. While CI runs, Conductor waits. A second red commit gets the Fresh Start.
  # Each step reads the Card through the real Gitea Adapter on the Gitea twin (test/support/adapters/git_host/gitea/twin.ex)
  # and the real GitHost Sensor, with the test Engineer (test/support/fake_ai_session.ex), then runs the Commands it
  # picked. The twin gives the red commits from the commit statuses (conductor#544). The keys that the Claude Code
  # Engineer types are unit tests (test/conductor/adapters/ai_session/claude_code_test.exs).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, the StateKeeper and the test
  # Engineer are named processes, and ObanUniqueJob writes to the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-66.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.StateKeeperReads
  alias Conductor.Test.ApprovalComments
  alias Conductor.Test.CardText

  # The walk of a Card that CIEnded stops: Build, with no fix, so the CommandPicker picks no fix Command.
  @waits %{
    stage: :build,
    fix: nil,
    fingerprint: nil,
    check: Conductor.Core.Lifecycle.Checks.CIEnded
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    {:ok, %{card: card}}
  end

  # Scenario: Conductor waits while CI runs

  defgiven ~r/^a Card in Build whose head commit has no CI result yet, or a pending one\z/,
           _,
           %{card: card} do
    drag_into_build(card)
    Twin.open_pull_request(card, "commit-1", ["lib/report.ex"])
    {:ok, %{ci_states: [nil, "pending"]}}
  end

  # Each tick walks the Card once with its CI as it is, or once with each CI state the Given names; it keeps each
  # walk.
  defwhen ~r/^the StateKeeper walks the Card\z/, _, %{card: card} = context do
    walks =
      for ci <- Map.get(context, :ci_states, [:as_is]) do
        if ci not in [:as_is, nil], do: Twin.ci(card, ci)
        tick(card)
        StateKeeperReads.walk(card)
      end

    {:ok, %{walks: walks}}
  end

  defthen ~r/^the walk stops at CIEnded and Conductor picks no Command\z/,
          _,
          %{card: card, walks: walks} do
    assert walks == [@waits, @waits]
    assert picked(card) == []
    assert FakeAISession.prompts() == []
    :ok
  end

  # Scenario: Conductor tells the Engineer once on the first red commit

  defgiven ~r/^a Card in Build with one red commit, its head\z/, _, %{card: card} do
    drag_into_build(card)
    Twin.open_pull_request(card, "commit-1", ["lib/report.ex"])
    Twin.ci(card, "failure")
    :ok
  end

  defwhen ~r/^the StateKeeper walks the Card two times\z/, _, %{card: card} do
    tick(card)
    tick(card)
  end

  defthen ~r/^Conductor picks TellEngineer one time, with the head commit as its fingerprint\z/,
          _,
          %{card: card} do
    assert picked(card) == [{"tell_engineer", "commit-1"}]
    assert FakeAISession.prompts() == [{card, "commit-1"}]
    :ok
  end

  # Scenario: A second red commit gets the Fresh Start, not a second prompt

  defgiven ~r/^a Card in Build with two red commits\z/, _, %{card: card} do
    drag_into_build(card)
    # The Engineer is between turns, so the Fresh Start types at once (conductor#274).
    HookPass.send(card, "Stop", DateTime.utc_now(), %{})
    Twin.open_pull_request(card, "commit-1", ["lib/report.ex"])
    Twin.ci(card, "failure")
    tick(card)
    Twin.push(card, "commit-2", "")
    tick(card)
    Twin.ci(card, "failure")
    :ok
  end

  defthen ~r/^Conductor picks the Fresh Start and not TellEngineer\z/, _, %{card: card} do
    # The first red commit got its one prompt; the second gets the Fresh Start alone.
    assert picked(card) == [
             {"tell_engineer", "commit-1"},
             {"fresh_start", "#{card}:fresh-start:commit-2"}
           ]

    assert FakeAISession.fresh_starts() == [card]
    assert FakeAISession.prompts() == [{card, "commit-1"}]
    :ok
  end

  # Scenario: A push makes Conductor wait again

  defgiven ~r/^a Card that Conductor told about a red commit\z/, _, %{card: card} do
    drag_into_build(card)
    Twin.open_pull_request(card, "commit-1", ["lib/report.ex"])
    Twin.ci(card, "failure")
    tick(card)
    assert FakeAISession.prompts() == [{card, "commit-1"}]
    :ok
  end

  defwhen ~r/^the Engineer pushes a new commit and its CI starts\z/, _, %{card: card} do
    Twin.push(card, "commit-2", "")
    tick(card)
  end

  defthen ~r/^the walk stops at CIEnded again\z/, _, %{card: card} do
    assert StateKeeperReads.walk(card) == @waits
    assert picked(card) == [{"tell_engineer", "commit-1"}]
    assert FakeAISession.prompts() == [{card, "commit-1"}]
    :ok
  end

  # The Owner drags the Card into Build, so its Engineer starts.
  defp drag_into_build(card) do
    Twin.move(card, "Build")
    tick(card)
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  # Each Command that ObanUniqueJob keeps for `card`, other than the start of its Engineer, the moves of the Card and
  # the posts of its Checks (conductor#54), as `{command, fingerprint}`, oldest first.
  # Each Command picked for `card`, with the red commit that a tell names (conductor#574), or else its fingerprint.
  defp picked(card) do
    for %{"card" => ^card, "command" => command} = args <- jobs(),
        command not in ["start_engineer", "move_card", "post_checks"],
        not ApprovalComments.approval_job?(args),
        do: {command, args["commit"] || args["fingerprint"]}
  end

  defp jobs do
    import Ecto.Query, only: [from: 2]

    Conductor.Runtime.Storage.Repo.all(from(job in Oban.Job, order_by: job.id, select: job.args))
  end
end
