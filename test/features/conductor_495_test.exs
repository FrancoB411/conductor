defmodule Conductor.Features.Conductor495Test do
  # dendral/conductor#495: Conductor updates a branch only when the branch truly lacks a master commit. Gitea stores a
  # pull request's `merge_base` some time after a push, so the stored field can name an old merge base. The GitHost
  # asks Gitea's compare API instead, and an update that Gitea refuses ends as done when a fresh read shows the branch
  # holds master. Each scenario drives the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as the tests of conductor#49 do.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-495.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.BuildQueueReads
  alias Conductor.Runtime.CommandJobs
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: A stale merge base

  defgiven ~r/^a pull request whose branch holds the newest master, and whose stored merge base is older\z/,
           _,
           _ do
    card = green_card_in_build()

    # Another Card merged; the Engineer merged that master into the branch and pushed, with green CI.
    Twin.move_master(card)
    Twin.merge_master(card, "pushed1")
    Twin.ci(card, "success")
    # Gitea has not yet stored the new merge base of the pull request.
    Twin.stale_merge_base(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor walks the Card\z/, _, %{card: card} do
    ticks(card, 2)
    :ok
  end

  defthen ~r/^MasterCurrent passes, and Conductor runs no update_branch\z/, _, %{card: card} do
    assert StateKeeperReads.facts(card).pull_request.behind == nil
    assert StateKeeperReads.results(card)[MasterCurrent].result == :pass
    assert jobs(card, "update_branch") == []
    assert %{head: "pushed1"} = Twin.pull_request(card)
  end

  # Scenario: A branch that truly lacks master

  defgiven ~r/^a pull request whose branch lacks the newest master commit\z/, _, _ do
    card = green_card_in_build()
    Twin.move_master(card)
    {:ok, %{card: card}}
  end

  defthen ~r/^Conductor runs update_branch once, as today\z/, _, %{card: card} do
    assert [%{state: "completed"}] = jobs(card, "update_branch")
    assert %{head: "update-1"} = Twin.pull_request(card)
    assert StateKeeperReads.facts(card).pull_request.behind == nil
  end

  # Scenario: Gitea refuses an update that has nothing to merge

  defgiven ~r/^an update_branch that Gitea answers with an error\z/, _, _ do
    card = green_card_in_build()
    Twin.move_master(card)

    # The walk picks the update, and it waits to run.
    read(card)
    assert [%{state: "available"}] = jobs(card, "update_branch")

    # Before it runs, the Engineer merges master and pushes: the update has nothing to merge, and Gitea answers 500.
    Twin.merge_master(card, "pushed1")
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor reads the branch again and it holds the newest master\z/,
          _,
          %{card: card} do
    drain()
    :ok
  end

  defthen ~r/^the Command ends as done, with no Conductor error\z/, _, %{card: card} do
    # A Conductor error comes from a Command that fails; this one ends at its first try, with no error.
    assert [%{state: "completed", attempt: 1, errors: []}] = jobs(card, "update_branch")
    assert %{head: "pushed1"} = Twin.pull_request(card)
  end

  # A Card of its own repository with a valid text, moved into Build by the Owner, whose pull request at c0ffee1 has
  # green CI and a passed code review. Its Engineer runs. MasterCurrent comes after CIGreen and the code review, so the
  # walk reaches it (conductor#630).
  defp green_card_in_build do
    card = Twin.add_card("current-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.ci(card, "success")

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "c0ffee1", "v1:inputs"))
      )

    card
  end

  defp jobs(card, command), do: CommandJobs.of(card, command)

  defp ticks(card, n), do: Enum.each(1..n, fn _n -> tick(card) end)

  # One tick of the Poller for the Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    read(card)
    drain()
  end

  # Each Sensor reads the Card, then the Build order names it.
  defp read(card) do
    :ok = BoardActions.read_column(card)
    :ok = BuildQueueReads.read(card)
  end

  defp drain, do: Oban.drain_queue(queue: :default)
end
