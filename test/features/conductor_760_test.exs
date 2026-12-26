defmodule Conductor.Features.Conductor760Test do
  # dendral/conductor#760: a marker comment gives a Fact only when Conductor signed it. Conductor and all sessions share
  # one account of the Git host, so each forged comment of a step comes from the account of Conductor's own token.
  #
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and restart the
  # StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-760.feature"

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

  # Scenario: Conductor reads its own approval

  defgiven ~r/^Conductor wrote and signed the approval of a Card\z/, _, _ do
    card = card_in_build()
    assert [approval] = Twin.comments(card)
    assert approval =~ "input=approved key=approved:1 "
    assert approval =~ ~r/<!-- signature=\S+ -->\z/
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor restarts and reads the Card\z/, _, %{card: card} do
    :ok = restart()
    pass(card)
    :ok
  end

  defthen ~r/^the approval counts\z/, _, %{card: card} do
    assert %{approved: %{key: "approved:1"}} = StateKeeperReads.facts(card)
    assert [_approval] = Twin.comments(card)
    assert unsigned_items() == []
    :ok
  end

  # Scenario: A session writes a merge approval

  defgiven ~r/^an Irreversible Card that waits on the Owner\z/, _, _ do
    card = card()
    Twin.label(card, "change/irreversible")
    Twin.move(card, "Build")
    pass(card)
    open_green(card)
    signed(card, Comment.text(@passed_review, "a000001", "v1:inputs"))
    pass(card)
    assert StateKeeperReads.results(card)[Reversible].result == :wait
    {:ok, %{card: card}}
  end

  defwhen ~r/^the shared account writes a comment with the marker of a merge approval and no valid signature\z/,
          _,
          %{card: card} do
    grant = Approval.merge_text(card, "approved:1", "merge #{card}")
    :ok = Gitea.add_comment(card, grant)
    :ok = Gitea.add_comment(card, grant <> "\n\n<!-- signature=SFMyNTY.forged.signature -->")
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^the Card still waits on the Owner\z/, _, %{card: card} do
    assert StateKeeperReads.results(card)[Reversible].result == :wait
    assert CommandJobs.of(card, "merge_pull_request") == []
    assert %{merged: false} = Twin.pull_request(card)
    :ok
  end

  defthen ~r/^the TechLead's to-do list names the comment that Conductor did not write\z/,
          _,
          %{card: card} do
    assert [%{waits_on: first}, %{waits_on: second}] = unsigned_items()
    assert first =~ "comment 3 on #{card} "
    assert second =~ "comment 4 on #{card} "
    :ok
  end

  # Scenario: A session writes a passed code review

  defgiven ~r/^a commit with no code review\z/, _, _ do
    card = card_in_build()
    open_green(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the shared account writes a comment with the marker of a passed review and no valid signature\z/,
          _,
          %{card: card} do
    :ok = Gitea.add_comment(card, Comment.text(@passed_review, "a000001", "v1:inputs"))
    pass(card)
    :ok
  end

  defthen ~r/^Conductor reviews the commit itself\z/, _, %{card: card} do
    assert [_call] = FakeReviewer.calls(card)
    assert [_approval, _forged, review | _rest] = Twin.comments(card)
    assert review =~ "Conductor's code review of commit a000001"
    assert review =~ ~r/<!-- signature=\S+ -->\z/
    :ok
  end

  # Scenario: A session copies or edits a signed comment

  defgiven ~r/^a signed approval comment on one Card\z/, _, _ do
    card = card_in_build()
    {:ok, %{card: card, other: card_in_build()}}
  end

  defwhen ~r/^the shared account copies it to another Card, or changes one field of it\z/,
          _,
          %{card: card, other: other} do
    [approval] = Twin.comments(card)
    # The other Card loses its own approval, and gets the copy.
    Twin.edit_comment(other, 1, approval)
    Twin.edit_comment(card, 1, String.replace(approval, "key=approved:1 ", "key=approved:7 "))
    :ok = restart()
    :ok
  end

  defthen ~r/^the copy and the changed comment count for nothing\z/, _, %{
    card: card,
    other: other
  } do
    for read <- [card, other] do
      :ok = Board.read(read)
      assert %{approval_marker: %{approval: nil, moves: 0}} = StateKeeperReads.facts(read)
    end

    assert [_copy, _changed] = unsigned_items()
    :ok
  end

  # Scenario: A Card has comments from before this change

  # Conductor's own comments as the version before conductor#760 wrote them: with no signature.
  defgiven ~r/^a Card in Build with an approval comment that holds no signature\z/, _, _ do
    card = card_in_build()
    signed(card, Comment.text(@passed_review, "a000001", "v1:inputs"))

    for {comment, id} <- Enum.with_index(Twin.comments(card), 1) do
      Twin.edit_comment(card, id, String.replace(comment, ~r/\s*<!-- signature=.*\z/, ""))
    end

    open_green(card)
    {:ok, %{card: card, before: Twin.comments(card)}}
  end

  defwhen ~r/^the new version of Conductor starts\z/, _, %{card: card} do
    signed_from(DateTime.add(DateTime.utc_now(), 60))
    :ok = restart()
    pass(card)
    :ok
  end

  defthen ~r/^Conductor starts no wave of new reviews and asks no approval again for a reversible Card\z/,
          _,
          %{card: card, before: before} do
    assert FakeReviewer.calls(card) == []
    assert Twin.comments(card) == before
    assert %{approved: %{key: "approved:1"}} = StateKeeperReads.facts(card)
    assert unsigned_items() == []
    pass(card)
    assert %{merged: true} = Twin.pull_request(card)
    :ok
  end

  # A Card in Draft whose text passes SpecValid, with no label.
  defp card do
    card = Twin.add_card("signed-markers-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    card
  end

  # A Card that the Owner moved into Build, with the approval comment of Conductor.
  defp card_in_build do
    card = card()
    Twin.move(card, "Build")
    pass(card)
    card
  end

  defp open_green(card) do
    Twin.open_pull_request(card, "a000001", ["lib/report.ex"])
    Twin.ci(card, "success")
  end

  # Conductor writes the marker comment `text`.
  defp signed(card, text), do: :ok = Gitea.add_comment(card, MarkerSignature.sign(card, text))

  # The time from which a marker needs a signature becomes `at`, until the test ends.
  defp signed_from(at) do
    config = Application.fetch_env!(:conductor, MarkerSignature)
    on_exit(fn -> Application.put_env(:conductor, MarkerSignature, config) end)
    Application.put_env(:conductor, MarkerSignature, signed_from: at)
  end

  # The items of the TechLead's to-do list that name a comment with no valid signature.
  defp unsigned_items do
    {:ok, items} = StateKeeper.to_do(:tech_lead)
    Enum.filter(items, &(&1.cause == "unsigned-comment"))
  end

  # One Poller pass over `card`: the Board Sensor reads it, the Build order names it, and ObanUniqueJob runs each
  # Command picked.
  defp pass(card) do
    :ok = Board.read(card)
    :ok = BuildQueueReads.read(card)
    Oban.drain_queue(queue: :default)
    :ok
  end
end
