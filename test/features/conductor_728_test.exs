defmodule Conductor.Features.Conductor728Test do
  # dendral/conductor#728: a merge of a commit that is no longer the newest of its branch ends with no error and no
  # second try, and the walk merges the new commit. Each scenario drives the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as conductor_49_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-728.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.StateKeeperReads
  alias Conductor.Test.APIRequests
  alias Conductor.Test.CardText

  # The commits A and B of the Story.
  @commit_a "c0ffee1"
  @commit_b "c0ffee2"

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    APIRequests.clock_fact()
    :ok
  end

  # Scenario: The branch moved before the merge

  defgiven ~r/^a Card in Review whose merge names the commit A\z/, _, _ do
    {:ok, %{card: card_with_waiting_merge()}}
  end

  defgiven ~r/^the branch of its pull request now ends at the commit B\z/, _, %{card: card} do
    move_branch(card)
    :ok
  end

  defwhen ~r/^the Command merge_pull_request runs\z/, _, %{card: card} do
    drain()
    StopsPass.run(DateTime.truncate(DateTime.utc_now(), :second))
    {:ok, %{card: card}}
  end

  defthen ~r/^it sends no merge to the Git host\z/, _, %{card: card} do
    # The failure on demand waits for the first merge that the Git host gets.
    assert Twin.fault(card, :merge) == 500
    assert %{merged: false} = Twin.pull_request(card)
  end

  defthen ~r/^it does not update the branch\z/, _, %{card: card} do
    # Master moved too, so an update would give the branch a new commit.
    assert Twin.fault(card, :update_pull) == 500
    assert %{head: @commit_b} = Twin.pull_request(card)
  end

  defthen ~r/^Oban runs it no more\z/, _, %{card: card} do
    assert [%{state: "cancelled", attempt: 1}] = merges(card)
    Oban.drain_queue(queue: :default, with_scheduled: true)
    assert [%{state: "cancelled", attempt: 1}] = merges(card)
  end

  defthen ~r/^the Card has no conductor-error Stop\z/, _, %{card: card} do
    {:ok, stops} = StopTable.of_card(card)
    refute "conductor-error" in Enum.map(stops, & &1.cause)
  end

  # Scenario: The new commit merges by itself

  defgiven ~r/^the Command for the commit A ended\z/, _, _ do
    card = card_with_waiting_merge()
    Twin.push(card, @commit_b, "")
    drain()
    assert [%{state: "cancelled"}] = merges(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the CI of the commit B is green\z/, _, %{card: card} do
    Twin.ci(card, "success")

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, @commit_b, "v1:inputs"))
      )

    for _tick <- 1..3, do: tick(card)
    :ok
  end

  defthen ~r/^Conductor merges the pull request at the commit B\z/, _, %{card: card} do
    assert %{merged: true, head: @commit_b} = Twin.pull_request(card)
  end

  # The Engineer pushes the commit B, and another Card merges, so B is behind master. A merge or an update that
  # Conductor sends uses up its failure on demand.
  defp move_branch(card) do
    Twin.push(card, @commit_b, "")
    Twin.move_master(card)
    Twin.fail(card, :merge, 500)
    Twin.fail(card, :update_pull, 500)
  end

  # A Card in Review whose code review passed on the commit A: the last read picked its merge, which waits to run.
  defp card_with_waiting_merge do
    card = Twin.add_card("moved-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, @commit_a, ["lib/report.ex"])
    Twin.ci(card, "success")

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, @commit_a, "v1:inputs"))
      )

    read(card)
    assert StateKeeperReads.stage(card) == :review
    assert [%{state: "available", args: %{"head" => @commit_a}}] = merges(card)
    card
  end

  defp merges(card), do: CommandJobs.of(card, "merge_pull_request")

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    read(card)
    drain()
  end

  defp read(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
  end

  defp drain, do: Oban.drain_queue(queue: :default)
end
