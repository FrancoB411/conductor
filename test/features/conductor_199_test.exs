defmodule Conductor.Features.Conductor199Test do
  # dendral/conductor#199: Conductor validates a Card's spec before its Engineer starts, so no Engineer builds from a
  # Card with a missing section or a broken Story (SpecValid). The steps drive the board reconcile on the test GitHost
  # (test/support/adapters/git_host/fake.ex) and the test Engineer (test/support/fake_ai_session.ex), then read the
  # TechLead's to-do Query through the real Endpoint. The Owner decided on the Card (Sat 2026-12-05) that this Card
  # builds the rule checks only, so the scenario of the semantic check is not in the feature file.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-199.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # Sat 2026-12-05, 1:00 PM EST: the Clock's time of the Poller pass after the move.
  @now ~U[2026-12-05 18:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, context} = BoardActions.start_board()
    {:ok, Map.put(context, :conn, build_conn())}
  end

  # Scenario: A Card with a broken Story stays in Draft

  defgiven ~r/^a Card in Draft whose Story has a Scenario with no Then step\z/, _, %{card: card} do
    story = """
    Feature: Broken
      As the Owner
      So that the test has a Card
      I want a Story with no Then step

      Scenario: No outcome
        Given a Card
        When the Owner moves it
    """

    Fake.write_card(card, CardText.valid(story: story))
    :ok
  end

  defwhen ~r/^the Owner moves it into Build\z/, _, %{card: card} do
    drag_into_build(card)
    reconcile()
  end

  defthen ~r/^SpecValid gives Fail, no Engineer starts, and the TechLead's to-do list names the Card and the failed rule\z/,
          _,
          %{card: card, conn: conn} do
    assert %{result: :fail} = StateKeeperReads.results(card)[SpecValid]
    assert StateKeeperReads.walk(card).stage == :draft
    assert FakeAISession.starts() == []

    StopsPass.run(@now)
    tech_lead = as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())

    assert %{"role" => "tech_lead", "items" => items} =
             json_response(get(tech_lead, "/api/queries/to_do"), 200)

    assert [item] = for(%{"card" => ^card} = item <- items, do: item)
    assert item["cause"] == "spec-invalid"
    assert item["text"] =~ ~s(Scenario "No outcome" has no Then step)
    :ok
  end
end
