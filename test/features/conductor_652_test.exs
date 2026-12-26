defmodule Conductor.Features.Conductor652Test do
  # dendral/conductor#652: the Owner approves the merge of an Irreversible Card with one grant line, "merge <repo>#<n>".
  # Conductor does not update the branch while the Card waits on the Owner. After the grant, the merge queue updates the
  # branch once, CI runs once, and Conductor merges the pull request in its turn.
  #
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex),
  # as conductor_548_test.exs does. The Owner's line goes through the TechLead's UserPromptSubmit hook, and the TechLead
  # spends the grant with its MCP tool, as conductor_447_test.exs does. The Card of the line is the Card of the scenario,
  # in place of conductor#546.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-652.feature"

  import Phoenix.ConnTest
  import Conductor.Test.APIRequests, only: [call_tool: 3, chat_line: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.Core.CodeReview.Comment
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.BuildQueueReads
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops, as: StopRows
  alias Conductor.StateKeeperReads
  alias Conductor.Test.APIRequests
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

  # Mon 2026-12-21, 9:00 AM EST.
  @t0 ~U[2026-12-21 14:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    tech_lead = APIRequests.tech_lead_chat()
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    {:ok, %{tech_lead: tech_lead}}
  end

  # Scenario: An Irreversible Card waits for the Owner with no update

  defgiven ~r/^an Irreversible Card in Review whose code review passed\z/, _, _ do
    card = waiting_card()
    {:ok, %{card: card}}
  end

  defwhen ~r/^another Card merges and master moves\z/, _, %{card: card} do
    Twin.move_master(card)
    pass(card)
    pass(card)
    :ok
  end

  defthen ~r/^Conductor does not update the Card's branch, and the Card stays on the Owner's to-do list\z/,
          _,
          %{card: card} do
    assert updates(card) == []
    assert %{head: "a000001"} = Twin.pull_request(card)
    assert StateKeeperReads.results(card)[Reversible].result == :wait

    # The Engineer ended its turn: only the Owner keeps the Card waiting.
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Done."})
    StopsPass.run(DateTime.add(@t0, 60))
    assert [%{cause: "owner-decision", ended_at: nil}] = open_stops(card)
    :ok
  end

  # Scenario: The Owner's grant merges the Card

  defgiven ~r/^an Irreversible Card in Review whose branch is behind master\z/, _, _ do
    card = waiting_card()
    Twin.move_master(card)
    pass(card)
    assert updates(card) == []
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Owner grants "merge conductor#546" and the TechLead spends the grant\z/,
          _,
          %{card: card, tech_lead: tech_lead} do
    grant_merge(tech_lead, card)
    :ok
  end

  defthen ~r/^the merge queue updates the branch once, CI runs once, and Conductor merges the pull request\z/,
          _,
          %{card: card} do
    # The first pass reads the Owner's approval of the merge, and the merge queue updates the branch in its turn.
    pass(card)
    assert [_update] = updates(card)
    assert %{head: "update-" <> _ = head, merged: false} = Twin.pull_request(card)

    # CI runs once, on the new commit, and Conductor merges that commit.
    Twin.ci(card, "success")
    pass(card)
    pass(card)
    assert [_update] = updates(card)
    assert %{head: ^head, merged: true} = Twin.pull_request(card)
    :ok
  end

  # Scenario: A red CI after the grant keeps the Card open

  defgiven ~r/^the Owner granted the merge of an Irreversible Card\z/, _, %{tech_lead: tech_lead} do
    card = waiting_card()
    Twin.move_master(card)
    pass(card)
    grant_merge(tech_lead, card)
    pass(card)
    assert [_update] = updates(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^CI fails on the updated branch\z/, _, %{card: card} do
    Twin.ci(card, "failure")
    pass(card)
    :ok
  end

  defthen ~r/^Conductor does not merge, and the Card goes back to its Engineer as a red CI\z/,
          _,
          %{card: card} do
    %{head: head} = pull = Twin.pull_request(card)
    assert pull.merged == false
    assert {card, head} in FakeAISession.prompts()
    assert merges(card) == []
    :ok
  end

  # An Irreversible Card that the Owner moved into Build and that went to Review: its open pull request at `a000001` has
  # green CI, the newest master and a passed code review. Its first passes write and read the approval of the move, and
  # its walk stops at Reversible, where the Card waits on the Owner.
  defp waiting_card do
    card = Twin.add_card("irreversible-#{System.unique_integer([:positive])}")
    Twin.write_card(card, @text)
    Twin.label(card, "change/irreversible")
    Twin.move(card, "Review")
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
    card
  end

  # The Owner's line "merge <card>" in the TechLead's chat, and the TechLead's call of the tool that spends it.
  defp grant_merge(tech_lead, card) do
    reply = chat_line(tech_lead, "merge #{card}")

    assert %{"granted" => %{"rule" => "approve_merge", "card" => ^card}} =
             json_response(reply, 201)

    assert %{"isError" => false} = call_tool(tech_lead, "approve_merge", %{card: card})
    Oban.drain_queue(queue: :default)

    # The grant is spent: a second call finds none.
    assert %{"isError" => true} = call_tool(tech_lead, "approve_merge", %{card: card})
  end

  # One Poller pass over `card`: the Board Sensor reads its column, the GitHost Sensor reads it, the Build order names
  # it, and ObanUniqueJob runs each Command picked.
  defp pass(card) do
    {:ok, column} = Gitea.column(card)
    :ok = StateKeeper.update(%Column{card: card, column: column})
    :ok = BuildQueueReads.read(card)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp updates(card), do: CommandJobs.of(card, "update_branch")
  defp merges(card), do: CommandJobs.of(card, "merge_pull_request")

  defp open_stops(card) do
    {:ok, stops} = StopRows.of_card(card)
    Enum.filter(stops, &is_nil(&1.ended_at))
  end
end
