defmodule Conductor.Features.Conductor759Test do
  # dendral/conductor#759: a Card that ever had the label `change/irreversible` merges only on the Owner's line
  # "merge <repo>#<n>", whoever takes the label off. The timeline of the Card on Gitea holds each change of its labels,
  # so an empty Conductor gives the same answer.
  #
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex).
  # The label goes off through the account of Conductor's own token, the one that all sessions share. The Owner's line
  # goes through the TechLead's chat, as conductor_652_test.exs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and restart the
  # StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-759.feature"

  import Phoenix.ConnTest
  import Conductor.MergeBudgetSteps, only: [restart: 0]
  import Conductor.Test.APIRequests, only: [call_tool: 3, chat_line: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.BuildQueueReads
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper.Stops, as: StopRows
  alias Conductor.StateKeeperReads
  alias Conductor.Test.APIRequests
  alias Conductor.Test.CardText

  @irreversible "change/irreversible"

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

  # Scenario: The label goes off after the move into Build

  defgiven ~r/^a Card in Build that the Owner approved with the label "change\/irreversible"\z/,
           _,
           _ do
    card = card()
    Twin.label(card, @irreversible)
    Twin.move(card, "Build")
    pass(card)
    assert [approval] = approvals(card)
    assert approval =~ "label=irreversible "
    {:ok, %{card: card}}
  end

  defwhen ~r/^an account takes the label off and each other Check passes\z/, _, %{card: card} do
    take_off(card)
    green(card)
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^Conductor does not merge the Card\z/, _, %{card: card} do
    refute_merged(card)

    # The comment of the change says that the Card had the label, and no comment promises a merge with no question.
    assert [change] = Enum.filter(Twin.comments(card), &(&1 =~ "key=label:reversible"))
    assert change =~ ~s(only on the Owner's line "merge #{card}")
    refute change =~ "merges the Card when its checks pass"
    :ok
  end

  defthen ~r/^the Card waits on the Owner's line "merge <repo>#<n>"\z/, _, %{card: card} do
    waits_on_the_owner(card)
  end

  # Scenario: The label goes off in Draft

  defgiven ~r/^a Card in Draft that had the label "change\/irreversible"\z/, _, _ do
    card = card()
    Twin.label(card, @irreversible)
    {:ok, %{card: card}}
  end

  defwhen ~r/^an account takes the label off and the Owner moves the Card into Build\z/,
          _,
          %{card: card} do
    take_off(card)
    Twin.move(card, "Build")
    green(card)
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^the approval comment says that the Card had the label\z/, _, %{card: card} do
    assert [approval] = approvals(card)
    assert approval =~ "the Card had the Irreversible label"
    assert approval =~ ~s(only on the Owner's line "merge #{card}")
    :ok
  end

  defthen ~r/^Conductor waits on the Owner's line "merge <repo>#<n>" before the merge\z/,
          _,
          %{card: card} do
    refute_merged(card)
    waits_on_the_owner(card)
  end

  # Scenario: The Owner approves the merge

  defgiven ~r/^a Card that had the label and waits on the Owner\z/, _, _ do
    card = card()
    Twin.label(card, @irreversible)
    take_off(card)
    Twin.move(card, "Build")
    green(card)
    pass(card)
    pass(card)
    refute_merged(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Owner writes "merge <repo>#<n>"\z/, _, %{card: card} do
    tech_lead = APIRequests.tech_lead_chat()

    assert %{"granted" => %{"rule" => "approve_merge", "card" => ^card}} =
             json_response(chat_line(tech_lead, "merge #{card}"), 201)

    assert %{"isError" => false} = call_tool(tech_lead, "approve_merge", %{card: card})
    Oban.drain_queue(queue: :default)
    :ok
  end

  defthen ~r/^Conductor merges the Card when its checks pass\z/, _, %{card: card} do
    pass(card)
    pass(card)
    assert %{merged: true} = Twin.pull_request(card)
    :ok
  end

  # Scenario: Conductor restarts

  # No Sensor reads the Card between the add and the removal of its label, so no memory and no comment of Conductor
  # holds the label.
  defgiven ~r/^a Card whose label went off while Conductor was stopped\z/, _, _ do
    card = card()
    Twin.move(card, "Build")
    pass(card)
    assert [approval] = approvals(card)
    refute approval =~ "Irreversible label"
    Twin.label(card, @irreversible)
    take_off(card)
    green(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor starts and reads the Card\z/, _, %{card: card} do
    :ok = restart()
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^the Card still waits on the Owner\z/, _, %{card: card} do
    refute_merged(card)
    waits_on_the_owner(card)
  end

  # Scenario: A Card never had the label

  defgiven ~r/^a Card with no "change\/irreversible" label in its history\z/, _, _ do
    card = card()
    Twin.label(card, "Building")
    :ok = Gitea.remove_label(card, "Building")
    Twin.move(card, "Build")
    {:ok, %{card: card}}
  end

  defwhen ~r/^its checks pass\z/, _, %{card: card} do
    green(card)
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^Conductor merges it with no question, as today\z/, _, %{card: card} do
    assert %{merged: true} = Twin.pull_request(card)
    assert [approval] = approvals(card)
    assert approval =~ "its label (Reversible), "
    :ok
  end

  # A Card in Draft whose text passes SpecValid, with no label.
  defp card do
    card = Twin.add_card("once-irreversible-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    card
  end

  # The account that all sessions share takes the label off.
  defp take_off(card) do
    :ok = Gitea.remove_label(card, @irreversible)
    refute @irreversible in Twin.labels(card)
  end

  # Each Check but Reversible passes: an open pull request with green CI, the newest master and a passed code review.
  defp green(card) do
    Twin.open_pull_request(card, "a000001", ["lib/report.ex"])
    Twin.ci(card, "success")

    :ok =
      Gitea.add_comment(
        card,
        MarkerSignature.sign(card, Comment.text(@passed_review, "a000001", "v1:inputs"))
      )
  end

  defp refute_merged(card) do
    assert %{merged: false} = Twin.pull_request(card)
    assert CommandJobs.of(card, "merge_pull_request") == []
    assert StateKeeperReads.results(card)[Reversible].result == :wait
  end

  # The Card's Stop is on the Owner, and its text says that the label went off, with the line that ends the wait.
  defp waits_on_the_owner(card) do
    # The Card's read comes after its Engineer's newest hook and after each done Command, whose time is the time of the
    # test, so no unread Fact hides the Stop (conductor#600).
    at = DateTime.add(DateTime.utc_now(:second), 3600)
    HookPass.send(card, "Stop", at, %{"last_assistant_message" => "Done."})
    StopsPass.run(at)
    pass(card)
    StopsPass.run(DateTime.add(at, 60))
    {:ok, stops} = StopRows.of_card(card)

    assert [%{cause: "owner-decision", text: text}] = Enum.filter(stops, &is_nil(&1.ended_at))
    assert text =~ "The Irreversible label went off this Card"
    assert text =~ ~s("merge #{card}")
    :ok
  end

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
