defmodule Conductor.Features.Conductor588Test do
  # dendral/conductor#588: the Gitea Adapter sends a branch update once. On a 5xx while the branch lacks master, the
  # job of update_branch fails, and ObanUniqueJob tries it again 5 minutes later. The Adapter sleeps no more.
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex),
  # as conductor_495_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-588.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.BuildQueueReads
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Test.CardText

  # Gitea's words for a branch that it cannot update from master (test/cassettes/gitea_update_branch_conflict.json).
  @conflict "merge failed because of conflict"

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  # ObanUniqueJob waits 5 minutes before the second try of a job.
  @first_backoff 5 * 60

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: Gitea answers 500 while the branch lacks master

  defgiven ~r/^a Card whose branch lacks the newest master\z/, _, _ do
    card = card_behind_master()
    {:ok, %{card: card}}
  end

  defwhen ~r/^Gitea answers 500 to its update_branch\z/, _, %{card: card} do
    # Two faults: an Adapter that sent the update again would use the second one.
    unless Twin.fault(card, :update_pull), do: Twin.fail_times(card, :update_pull, 2, 500)
    tick(card)
    :ok
  end

  defthen ~r/^the job fails at once, and Oban tries it again 5 minutes later\z/, _, %{card: card} do
    assert [%{state: "retryable", attempt: 1} = job] = CommandJobs.of(card, "update_branch")
    assert [%{"error" => error}] = job.errors
    assert error =~ "Gitea answers 409 for a conflict, so this is no conflict."
    wait = DateTime.diff(job.scheduled_at, job.attempted_at)
    assert wait in (@first_backoff - 5)..(@first_backoff + 5)

    # The Adapter sent the update once: one of the two faults is left, and the branch is as before.
    assert Twin.fault(card, :update_pull) == {:times, 1, 500}
    assert %{head: "c0ffee1"} = Twin.pull_request(card)

    # Gitea answers the next 500, so the second try fails too; the third try updates the branch.
    retry()
    assert [%{state: "retryable", attempt: 2}] = CommandJobs.of(card, "update_branch")
    retry()
    assert [%{state: "completed", attempt: 3}] = CommandJobs.of(card, "update_branch")
    assert %{head: "update-1"} = Twin.pull_request(card)
  end

  # Scenario: Gitea answers 500 while the branch holds master

  defgiven ~r/^a Card whose branch already holds the newest master\z/, _, _ do
    card = card_behind_master()

    # The walk picks the update, and it waits to run.
    read(card)
    assert [%{state: "available"}] = CommandJobs.of(card, "update_branch")

    # Before it runs, the Engineer merges master and pushes. The twin answers 500 to an update with nothing to merge,
    # as Gitea did on Wed 2026-12-16 (conductor#495).
    Twin.merge_master(card, "pushed1")
    Twin.fail(card, :update_pull, 500)
    {:ok, %{card: card}}
  end

  defthen ~r/^the update is done, and Oban tries nothing again\z/, _, %{card: card} do
    assert [%{state: "completed", attempt: 1, errors: []}] = CommandJobs.of(card, "update_branch")
    retry()
    assert [%{state: "completed", attempt: 1}] = CommandJobs.of(card, "update_branch")
    assert %{head: "pushed1"} = Twin.pull_request(card)
  end

  # Scenario: Gitea answers 409

  defgiven ~r/^a Card whose branch conflicts with master\z/, _, _ do
    card = card_behind_master()
    Twin.conflict(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^Gitea answers 409 to its update_branch\z/, _, %{card: card} do
    tick(card)
    :ok
  end

  defthen ~r/^the Engineer gets one line that names the conflict\z/, _, %{card: card} do
    assert [line] = conflict_lines(card)
    assert line =~ @conflict
    assert [%{state: "completed", attempt: 1}] = CommandJobs.of(card, "update_branch")

    # Oban tries nothing again, so the Engineer gets no second line.
    retry()
    assert length(conflict_lines(card)) == 1
    assert %{head: "c0ffee1"} = Twin.pull_request(card)
  end

  defp conflict_lines(card),
    do: for({^card, text} <- FakeAISession.notices(), text =~ "cannot update", do: text)

  # A Card of its own repository with a valid text in Build, whose pull request at c0ffee1 has green CI, and lacks the
  # newest master: another Card merged. Its Engineer runs. MasterCurrent comes after CIGreen and the code review, so the
  # walk reaches it: the code review passed c0ffee1 (conductor#630).
  defp card_behind_master do
    card = Twin.add_card("behind-#{System.unique_integer([:positive])}")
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

    Twin.move_master(card)
    card
  end

  # One Poller pass for the Card, then each Command it picked.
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

  # Runs each job that waits for a later try, at once.
  defp retry, do: Oban.drain_queue(queue: :default, with_scheduled: true)
end
