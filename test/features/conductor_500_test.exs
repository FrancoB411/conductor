defmodule Conductor.Features.Conductor500Test do
  # dendral/conductor#500: SpecValid stops a Card whose `### Audit` has no line that starts with `Reuse:`, so no
  # Engineer starts a Card whose author did not answer the reuse rule. SpecValid checks only that the answers exist; the
  # code review judges them. The steps drive the board reconcile on the test GitHost
  # (test/support/adapters/git_host/fake.ex) and the test Engineer (test/support/fake_ai_session.ex), then read the
  # TechLead's to-do Query through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-500.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [tech_lead_to_do: 2]
  import Phoenix.ConnTest, only: [build_conn: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  # Fri 2026-12-18, 1:00 PM EST: the Clock's time of the Poller pass after the move.
  @now ~U[2026-12-18 18:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A Card with no Reuse line stays in Draft

  defgiven ~r/^a Card whose Audit section has no line that starts with "Reuse:"\z/, _, %{
    card: card
  } do
    audit = "- **Gaps:** None.\n- **Changes the design:** None."
    text = CardText.valid(put: %{"Audit" => audit})
    assert text =~ "### Audit\n"
    refute text =~ "Reuse:"
    Fake.write_card(card, text)
    :ok
  end

  defwhen ~r/^the Owner moves the Card into Build\z/, _, %{card: card} do
    drag_into_build(card)
    reconcile()
  end

  defthen ~r/^the Card stays in Draft, and its spec-invalid Stop names the missing Reuse line\z/,
          _,
          %{card: card} do
    assert %{result: :fail} = StateKeeperReads.results(card)[SpecValid]
    assert StateKeeperReads.walk(card).stage == :draft
    assert FakeAISession.starts() == []

    StopsPass.run(@now)
    assert [item] = tech_lead_to_do(build_conn(), card)
    assert item["cause"] == "spec-invalid"
    assert item["text"] =~ "Reuse:"
    :ok
  end

  # Scenario: A Card with a Reuse line passes

  defgiven ~r/^a Card whose Audit section starts with a Reuse line that answers "(?<answer>[^"]+)"\z/,
           %{answer: answer},
           %{card: card} do
    text = CardText.valid(put: %{"Audit" => "- **Reuse:** " <> answer <> "\n- **Gaps:** None."})
    assert text =~ "### Audit\n- **Reuse:** None: the plan adds no new module"
    Fake.write_card(card, text)
    :ok
  end

  defthen ~r/^SpecValid passes the Card\z/, _, %{card: card} do
    assert %{result: :pass} = StateKeeperReads.results(card)[SpecValid]
    assert FakeAISession.starts() == [card]
  end
end
