defmodule Conductor.Features.Conductor794Test do
  # dendral/conductor#794: a Card whose pull request is a draft, and whose Engineer paused, waits on the TechLead.
  # Before it, a Card with a paused draft got a conductor-error Stop that said "Conductor has a bug", while no Command
  # of Conductor ends a draft. The steps drive one Card through the test GitHost
  # (test/support/adapters/git_host/fake.ex), the test Engineer and the Clock, as conductor#496 does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-794.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [clock_fact: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.NotDraft
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads

  @t0 ~U[2026-12-27 11:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The Engineer paused and the pull request is a draft

  defgiven ~r/^a Card in Build with a draft pull request and green CI\z/, _, %{card: card} do
    in_build(card, "WIP: The report")
    Fake.ci_passed(card)
    :ok
  end

  defgiven ~r/^its Engineer is idle and asked no question\z/, _, %{card: card} do
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "I wait for the Owner step."})
    reconcile()
    assert %{stage: :build, check: NotDraft} = StateKeeperReads.walk(card)
    :ok
  end

  defwhen ~r/^10 minutes pass with no Command of Conductor\z/, _, _context do
    clock_fact(later(10 * 60 + 5))
    :ok
  end

  defthen ~r/^the Card's Stop has the Cause "(?<cause>[a-z-]+)"\z/, %{cause: cause}, %{card: card} do
    assert [%Stop{cause: ^cause, ended_at: nil}] = stops(card)
    :ok
  end

  defthen ~r/^its text names the draft pull request\z/, _, %{card: card} do
    {:ok, items} = StateKeeper.to_do(:tech_lead)
    assert [%{ender: "tech-lead", text: text}] = Enum.filter(items, &(&1.card == card))
    assert text =~ "Pull request #1 is still a draft"
    assert text =~ "I wait for the Owner step."
    :ok
  end

  # Scenario: The Engineer still works on a draft

  defgiven ~r/^a Card in Build with a draft pull request\z/, _, %{card: card} do
    in_build(card, "WIP: The report")
    :ok
  end

  defgiven ~r/^its Engineer works\z/, _, %{card: card} do
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go. <!-- from=tech-lead -->"})
    :ok
  end

  defwhen ~r/^Conductor reads the Card\z/, _, %{card: card} do
    reconcile()
    assert %{stage: :build, check: NotDraft} = StateKeeperReads.walk(card)
    for minutes <- [1, 11, 60], do: clock_fact(later(minutes * 60))
    :ok
  end

  defthen ~r/^the Card has no Stop\z/, _, %{card: card} do
    assert stops(card) == []
    :ok
  end

  # Scenario: A real wait on Conductor stays an error

  defgiven ~r/^a Card in Build with a pull request that is no draft and each Check passed\z/,
           _,
           %{card: card} do
    in_build(card, "The report")
    Fake.ci_passed(card)
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed."})

    # Each Check up to Conductor's own code review passed, and the step cancels that review: so only a Command of
    # Conductor moves the Card on, and none runs. A Card that passed the review too is in Review, not in Build.
    :ok = Board.read_all()
    :ok = CommandJobs.cancel(card, "review_code")
    Oban.drain_queue(queue: :default)
    assert %{stage: :build, check: CodeReviewPassed} = StateKeeperReads.walk(card)
    :ok
  end

  # The Card is in Build with the open pull request `title`, and its Engineer runs.
  defp in_build(card, title) do
    StopsPass.run(@t0)
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Agent.update(Fake, &put_in(&1, [card, :pull_request, :title], title))
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)
end
