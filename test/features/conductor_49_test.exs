defmodule Conductor.Features.Conductor49Test do
  # dendral/conductor#49: a Command whose check fails tries to pass it, and Conductor stops a Card only for a decision
  # that a person must make. Part 2 (folded from card 197) runs MasterCurrent in Build. Each scenario drives the real
  # Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), as the tests of conductor#204
  # do: the twin holds the newest commit of master, the merge base of each pull request and its conflicts.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-49.feature"

  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # A Card whose text passes SpecValid (conductor#199).
  @text CardText.valid(
          story: """
          Feature: The Owner reads the report
            Scenario: The report names the Card
              Given a Card
              When the report runs
              Then the report holds it
          """,
          put: %{
            "Success Criteria" => "- The report names the Card in its first line. Test: unit"
          }
        )

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # A passed code review, as Conductor writes it on the Card (conductor#165).
  @passed_review %{rows: [], score: {"9", "None."}, round: 1, blocking: [], verdict: "pass"}

  # Gitea's words for a branch that it cannot update from master (test/cassettes/gitea_update_branch_conflict.json).
  @conflict "merge failed because of conflict"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: A failed check with a known fix applies the fix and the Command goes on

  defgiven ~r/^a Card whose pull request is behind master\z/, _, _ do
    card = reviewed_card()
    # The walk picked the merge of c0ffee1; then another Card merged, before the merge ran.
    assert [_merge] = waiting(card, "merge_pull_request")
    Twin.move_master(card)
    {:ok, %{card: card}}
  end

  defgiven ~r/^the GitHost refuses the merge because the branch is behind master\z/,
           _,
           %{card: card} do
    Twin.fail(card, :merge, 405)
    :ok
  end

  defwhen ~r/^ObanUniqueJob runs the Command MergePullRequest\z/, _, _ do
    drain()
    :ok
  end

  defthen ~r/^the Command updates the branch from master\z/, _, %{card: card} do
    assert %{merged: false, head: "update-1"} = Twin.pull_request(card)
  end

  defthen ~r/^the Command gives no error, so the Card goes on to the next walk\z/,
          _,
          %{card: card} do
    assert job_states(card, "merge_pull_request") == ["completed"]

    # The next walk waits on CI of the new commit, then merges it.
    tick(card)
    assert StateKeeperReads.facts(card).pull_request.head == "update-1"
    assert StateKeeperReads.results(card)[CIEnded].result == :wait
    Twin.ci(card, "success")
    ticks(card, 3)
    assert %{merged: true, head: "update-1"} = Twin.pull_request(card)
  end

  # Scenario: A Command that needs the Card on the Board puts it in Draft for the Owner's approval

  defgiven ~r/^a Card that is in no column of the Board project\z/, _, _ do
    card = Twin.add_card("draft-#{System.unique_integer([:positive])}")
    other = Twin.add_card("draft-#{System.unique_integer([:positive])}")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.take_off_board(card)
    Twin.take_off_board(other)
    {:ok, %{card: card, other: other}}
  end

  defwhen ~r/^a Command that needs the Card on the Board runs for that Card\z/,
          _,
          %{card: card} do
    :ok =
      ObanUniqueJob.enqueue(
        %{command: :merge_pull_request, card: card, fingerprint: "c0ffee1", head: "c0ffee1"},
        "A test enqueues it."
      )

    drain()
    :ok
  end

  defthen ~r/^Conductor puts the Card in Draft with the GitHost Adapter's add \(conductor#77\)\z/,
          _,
          %{card: card} do
    assert Twin.column(card) == "Draft"
    assert %{merged: false} = Twin.pull_request(card)
    # The Command stopped: Oban runs it no more.
    assert job_states(card, "merge_pull_request") == ["cancelled"]
  end

  defthen ~r/^Conductor writes one comment: the Card was on no column, it is in Draft now, and the Owner's move into Build approves it\z/,
          _,
          %{card: card} do
    assert [comment] = Twin.comments(card)
    assert comment =~ "no column of the Board"
    assert comment =~ "Draft"
    assert comment =~ "move into Build approves it"
  end

  defthen ~r/^Conductor puts no other Card in Draft: it never sweeps for Cards with no column\z/,
          _,
          %{other: other} do
    assert Twin.column(other) == nil
    assert Twin.comments(other) == []
  end

  # Scenario: A merge conflict goes to the Engineer

  defgiven ~r/^a Card whose branch the GitHost cannot update from master\z/, _, _ do
    card = reviewed_card()
    assert [_merge] = waiting(card, "merge_pull_request")

    # Another Card merged and changed the same lines, before the merge ran; Gitea refuses a pull request that it cannot
    # merge, as the recorded answer shows (test/cassettes/gitea_merge_behind.json).
    Twin.move_master(card)
    Twin.conflict(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Command MergePullRequest gets the GitHost's refusal\z/, _, %{card: card} do
    drain()

    # The merge stopped; the next walk stops at MasterCurrent, whose fix hands the conflict to the Engineer.
    assert job_states(card, "merge_pull_request") == ["cancelled"]
    tick(card)
    :ok
  end

  defthen ~r/^Conductor types the GitHost's reason into the Engineer's session, to merge master and push\z/,
          _,
          %{card: card} do
    assert [line] = conflict_lines(card)
    assert line =~ @conflict
    assert line =~ "c0ffee1"
    assert line =~ "merge master into your branch"
    assert line =~ "push"
  end

  defthen ~r/^the Card stays in Review, and the merge runs again after the push\z/,
          _,
          %{card: card} do
    assert Twin.column(card) == "Review"
    assert %{merged: false, head: "c0ffee1"} = Twin.pull_request(card)

    Twin.merge_master(card, "pushed1")
    Twin.ci(card, "success")
    ticks(card, 3)
    assert %{merged: true, head: "pushed1"} = Twin.pull_request(card)
    {:ok, %{pushed?: true}}
  end

  defthen ~r/^Conductor types no second line for the same newest commit\z/, _, %{card: card} do
    # The merge ended the Card; the line of c0ffee1 came once, though the walk ran again after it.
    assert length(conflict_lines(card)) == 1
  end

  # Scenario: Conductor updates a branch behind master in Build

  defgiven ~r/^a Card in Build whose pull request is behind master and has no conflict\z/,
           _,
           _ do
    card = card_in_build()
    Twin.ci(card, "success")
    # The code review passed c0ffee1: the review runs before the branch update (conductor#630).
    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "c0ffee1", "v1:inputs"))
      )

    # Another Card merged into master.
    Twin.move_master(card)
    {:ok, %{card: card}}
  end

  # The first tick's walk stops at MasterCurrent. Since conductor#548 the Card's own Event updates no branch: the merge
  # queue of the Build queue pass at the next tick's board reconcile updates it, as the next green branch of its repo.
  defwhen ~r/^the Walk runs BuildToReview\z/, _, %{card: card} do
    ticks(card, 2)
    :ok
  end

  defthen ~r/^MasterCurrent fails, Conductor updates the branch once for that master commit, and CI runs on the new commit\z/,
          _,
          %{card: card} do
    # The walk of the last read stopped at MasterCurrent, and its fix updated the branch.
    assert StateKeeperReads.results(card)[MasterCurrent].result == :fail
    assert %{head: "update-1"} = Twin.pull_request(card)

    ticks(card, 2)
    # One update: the walk waits on CI of the new commit.
    assert %{head: "update-1"} = Twin.pull_request(card)
    assert StateKeeperReads.facts(card).pull_request.behind == nil
    assert StateKeeperReads.results(card)[CIEnded].result == :wait
    assert StateKeeperReads.stage(card) == :build

    # CI passes on the new commit, which has the newest master, and the Card reaches Review.
    Twin.ci(card, "success")
    ticks(card, 2)
    assert StateKeeperReads.results(card)[MasterCurrent].result == :pass
    assert %{head: "update-1"} = Twin.pull_request(card)
    assert Twin.column(card) == "Review"
  end

  # Scenario: A conflict in Build goes to the Engineer

  defgiven ~r/^a Card in Build whose branch the GitHost cannot update from master\z/, _, _ do
    card = card_in_build()
    Twin.ci(card, "success")
    Twin.move_master(card)
    Twin.conflict(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the update is refused\z/, _, %{card: card} do
    tick(card)
    :ok
  end

  defthen ~r/^the Engineer gets one line that names the conflict, and the Card stays in Build\z/,
          _,
          %{card: card} do
    assert [line] = conflict_lines(card)
    assert line =~ @conflict
    assert line =~ "c0ffee1"

    # Passes with the same commit and master give no second line.
    ticks(card, 2)
    assert length(conflict_lines(card)) == 1

    # Master moves again before the Engineer pushes: the update names the commit and master, so it runs once more for
    # the new master, and the Engineer gets one line for it (conductor#574).
    Twin.move_master(card)
    ticks(card, 2)
    assert length(conflict_lines(card)) == 2
    assert Twin.column(card) == "Build"
    assert %{head: "c0ffee1"} = Twin.pull_request(card)
  end

  # A reversible Card of its own repository with @text, moved into Build by the Owner, whose pull request at c0ffee1
  # waits on CI. Its Engineer runs. MasterCurrent comes after CIGreen, so each scenario puts a green CI first.
  defp card_in_build do
    card = Twin.add_card("current-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    card
  end

  # The Card in Review, whose code review passed on c0ffee1: the last read picked the move to Review and the merge, and
  # both wait to run. The review comes before Review, so the same read picks both (conductor#630).
  defp reviewed_card do
    card = card_in_build()
    Twin.ci(card, "success")
    until_merge_waits(card, 5)
    assert StateKeeperReads.stage(card) == :review
    assert [_move] = waiting(card, "move_card")
    assert [review] = Enum.filter(Twin.comments(card), &(&1 =~ "<!-- code-review "))
    assert review =~ "verdict=pass"
    card
  end

  # Reads the Card, and runs the picked Commands, until a read picks the merge; at most `n` reads.
  defp until_merge_waits(card, n) when n > 0 do
    read(card)

    if waiting(card, "merge_pull_request") == [] do
      drain()
      until_merge_waits(card, n - 1)
    end
  end

  defp conflict_lines(card),
    do: for({^card, text} <- FakeAISession.notices(), text =~ "cannot update", do: text)

  # The jobs of `command` for `card` that wait to run.
  defp waiting(card, command),
    do: Enum.filter(jobs(card, command), &(&1.state in ["available", "scheduled"]))

  defp job_states(card, command), do: Enum.map(jobs(card, command), & &1.state)

  defp jobs(card, command),
    do:
      Repo.all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == ^command,
          order_by: job.id
        )
      )

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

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
