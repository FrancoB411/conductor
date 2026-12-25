defmodule Conductor.Features.Conductor740Test do
  # dendral/conductor#740: a move of a Card back to Draft ends each approval for good, also over a restart. The
  # timeline of the Card on Gitea holds its approval comment and its later moves, so an empty Conductor reads that a
  # person moved the Card after its approval.
  #
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex)
  # and restarts the StateKeeper, as a Deploy does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and restart the
  # StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-740.feature"

  import Conductor.MergeBudgetSteps, only: [restart: 0]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.Approval
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.BuildQueueReads
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.CommandJobs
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

  # Scenario: A restart keeps a withdrawn approval withdrawn

  defgiven ~r/^the Owner granted the merge of the Irreversible Card A, and then moved it back to Draft\z/,
           _,
           _ do
    card = granted_card()
    Twin.move(card, "Draft")
    :ok = Board.read(card)
    {:ok, %{card: card}}
  end

  # An empty StateKeeper holds no Card in Draft, and no Sensor reads one: the withdrawal is in no memory.
  defgiven ~r/^its Engineer ended, and Conductor restarted\z/, _, %{card: card} do
    :ok = FakeAISession.end_session(card)
    :ok = restart()
    :ok
  end

  defwhen ~r/^the Owner moves Card A into Build again\z/, _, %{card: card} do
    Twin.move(card, "Build")
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^Card A waits for a new grant of its merge\z/, _, %{card: card} do
    waits_for_a_new_grant(card)
  end

  # Scenario: The move to Draft happens while Conductor is down

  defgiven ~r/^the Owner granted the merge of the Irreversible Card A\z/, _, _ do
    {:ok, %{card: granted_card()}}
  end

  defgiven ~r/^the Owner moved Card A to Draft and into Build again while no copy of Conductor ran\z/,
           _,
           %{card: card} do
    # No Sensor reads the Card between the two moves.
    Twin.move(card, "Draft")
    Twin.move(card, "Build")
    :ok
  end

  defwhen ~r/^Conductor starts\z/, _, %{card: card} do
    :ok = restart()
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^Card A waits for a new grant of its merge, or its moves on Gitea prove the order\z/,
          _,
          %{card: card} do
    waits_for_a_new_grant(card)
  end

  # Scenario: An approval with no move to Draft survives a restart

  defgiven ~r/^the Owner granted the merge of the Irreversible Card B in Build\z/, _, _ do
    {:ok, %{card: granted_card()}}
  end

  defwhen ~r/^Conductor restarts\z/, _, %{card: card} do
    :ok = restart()
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^the grant of Card B still counts\z/, _, %{card: card} do
    assert StateKeeperReads.results(card)[Reversible].result == :pass
    assert [_approval] = approvals(card)
    :ok
  end

  # The Card waits on the Owner and does not merge, its newest move has an approval of its own, and a new grant counts.
  defp waits_for_a_new_grant(card) do
    assert StateKeeperReads.results(card)[Reversible].result == :wait
    assert CommandJobs.of(card, "merge_pull_request") == []
    assert [_first, second] = approvals(card)
    assert second =~ "key=approved:2 "

    grant(card, "approved:2")
    pass(card)
    assert StateKeeperReads.results(card)[Reversible].result == :pass
    :ok
  end

  # An Irreversible Card in Build whose merge the Owner granted: its branch is behind master, so the walk passes
  # Reversible and the merge waits.
  defp granted_card do
    card = Twin.add_card("withdrawn-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.label(card, "change/irreversible")
    Twin.move(card, "Build")
    Twin.open_pull_request(card, "a000001", ["lib/report.ex"])
    Twin.ci(card, "success")

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "a000001", "v1:inputs"))
      )

    pass(card)
    pass(card)
    assert StateKeeperReads.results(card)[Reversible].result == :wait

    Twin.move_master(card)
    pass(card)
    grant(card)
    :ok = Board.read(card)
    assert StateKeeperReads.results(card)[Reversible].result == :pass
    card
  end

  # The comment that the Command ApproveMerge writes for the Owner's grant line (conductor#652).
  defp grant(card, approval \\ "approved:1"),
    do:
      :ok =
        Gitea.add_comment(
          card,
          MarkerSignature.sign(card, Approval.merge_text(card, approval, "merge #{card}"))
        )

  # One Poller pass over `card`: the Board Sensor reads it, the Build order names it, and ObanUniqueJob runs each
  # Command picked.
  defp pass(card) do
    :ok = Board.read(card)
    :ok = BuildQueueReads.read(card)
    Oban.drain_queue(queue: :default)
    :ok
  end

  # The approval comments of Conductor on the Card, oldest first.
  defp approvals(card),
    do: Enum.filter(Twin.comments(card), &(&1 =~ "<!-- approved-input-changed input=approved "))
end
