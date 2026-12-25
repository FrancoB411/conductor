defmodule Conductor.Features.Conductor339Test do
  # dendral/conductor#339: a pull request merges only on the newest master, with CI of its newest commit. The Check
  # MasterCurrent and its fix UpdateBranch keep that rule alone: no CI check fails a branch behind master, so the
  # Engineer hears nothing when master moves. CommitMatches, CIEnded and CIGreen read the newest commit, so an old
  # result, green or red, never counts for a changed pull request.
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), as
  # conductor_49_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-339.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Runtime.StateKeeper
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

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: Master moves under an open pull request

  defgiven ~r/^a Card in Build whose pull request is green\z/, _, _ do
    card = green_card_in_build()
    {:ok, %{card: card, told: tells(card)}}
  end

  defwhen ~r/^another Card merges into master\z/, _, %{card: card} do
    Twin.move_master(card)
    tick(card)
    :ok
  end

  defthen ~r/^Conductor updates the branch of the pull request from master\z/,
          _,
          %{card: card} do
    assert StateKeeperReads.results(card)[MasterCurrent].result == :fail
    assert %{merged: false, head: "update-1"} = Twin.pull_request(card)
  end

  defthen ~r/^no CI check fails because the branch was behind master\z/, _, %{card: card} do
    # No CI file of this repo compares the branch with master. The job `PR current` stays only as a no-op, because
    # Conductor reads the required checks from the CI files of master (shortcut sc-51266c90).
    refute File.exists?("scripts/check-pr-current.sh")

    refute Enum.any?(
             Path.wildcard(".gitea/workflows/*.yml"),
             &(File.read!(&1) =~ "check-pr-current")
           )

    # The job of `PR current` checks out no code and only prints a line, so it passes on any branch.
    no_op = File.read!(".gitea/workflows/pr-current.yml")
    refute no_op =~ "actions/checkout"
    assert [_echo] = Regex.scan(~r/^\s+run: /m, no_op)

    # CI runs on the new commit, which holds the newest master, and the Card reaches Review with no red CI.
    Twin.ci(card, "success")
    ticks(card, 2)
    assert StateKeeperReads.results(card)[CIGreen].result == :pass
    assert StateKeeperReads.results(card)[MasterCurrent].result == :pass
    assert Twin.column(card) == "Review"
  end

  defthen ~r/^Conductor tells the Engineer nothing about it\z/, _, %{card: card, told: told} do
    assert tells(card) == told
    assert for({^card, _commit} <- FakeAISession.prompts(), do: :red) == []
  end

  # Scenario: An old result never counts

  defgiven ~r/^a pull request whose branch Conductor updated from master\z/, _, _ do
    card = green_card_in_build()
    Twin.move_master(card)
    tick(card)
    assert %{head: "update-1"} = Twin.pull_request(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^CI has not reported on the new commit yet\z/, _, %{card: card} do
    ticks(card, 3)
    :ok
  end

  defthen ~r/^the Card does not reach Review and does not merge\z/, _, %{card: card} do
    # The green CI of c0ffee1 does not count for update-1.
    assert StateKeeperReads.facts(card).pull_request.head == "update-1"
    assert StateKeeperReads.results(card)[CIEnded].result == :wait
    assert StateKeeperReads.stage(card) == :build
    assert Twin.column(card) == "Build"
    assert %{merged: false, head: "update-1"} = Twin.pull_request(card)
  end

  defgiven ~r/^a pull request on which a Check failed on its old commit\z/, _, %{card: card} do
    # CI ends red on update-1: CIGreen fails, and the Engineer gets the red CI.
    Twin.ci(card, "failure")
    tick(card)
    assert StateKeeperReads.results(card)[CIGreen].result == :fail
    assert {card, "update-1"} in FakeAISession.prompts()
    :ok
  end

  defwhen ~r/^the branch gets a new commit\z/, _, %{card: card} do
    Twin.push(card, "fix-1", @diff)
    tick(card)
    :ok
  end

  defthen ~r/^the Conductor runs that Check again on the new commit\z/, _, %{card: card} do
    # Before CI reports on fix-1, the red result of update-1 does not stand for it: the walk waits on CI.
    assert StateKeeperReads.facts(card).pull_request.head == "fix-1"
    assert StateKeeperReads.results(card)[CIEnded].result == :wait

    Twin.ci(card, "success")
    tick(card)
    assert StateKeeperReads.results(card)[CIGreen].result == :pass
  end

  defthen ~r/^the old failed result does not hold the Card\z/, _, %{card: card} do
    # The Card goes on through Review, and Conductor merges fix-1, which holds the newest master.
    ticks(card, 3)
    assert %{merged: true, head: "fix-1"} = Twin.pull_request(card)
    # The red CI of update-1 went to the Engineer once; fix-1 got none.
    refute {card, "fix-1"} in FakeAISession.prompts()
  end

  # A reversible Card of its own repository with @text, moved into Build by the Owner, whose pull request at c0ffee1
  # has a green CI and a passed code review: the review runs before the branch update (conductor#630). Its Engineer
  # runs.
  defp green_card_in_build do
    card = Twin.add_card("green-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.move(card, "Build")
    tick(card)

    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "c0ffee1", "v1:inputs"))
      )

    card
  end

  # Each text typed into the Card's Engineer: the red CI prompts and the notices.
  defp tells(card),
    do:
      for({^card, commit} <- FakeAISession.prompts(), do: {:red, commit}) ++
        for({^card, text} <- FakeAISession.notices(), do: text)

  defp ticks(card, n), do: for(_n <- 1..n, do: tick(card))

  # One tick of the Poller for one Card: each Sensor reads it, the board reconcile gives the Build order, whose Build
  # queue pass picks the update of a branch behind master (conductor#548), and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    :ok = StateKeeper.update(%BuildOrder{order: [card]})
    Oban.drain_queue(queue: :default)
  end
end
