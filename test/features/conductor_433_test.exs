defmodule Conductor.Features.Conductor433Test do
  # dendral/conductor#433: put_in_draft refuses a Card whose text breaks a rule of the Card spec, so the Owner never
  # starts a Card that SpecValid stops.
  #
  # The steps drive the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), and
  # the TechLead calls the MCP tools `put_in_draft` and `action_log`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-433.feature"

  import Phoenix.ConnTest, only: [build_conn: 0]
  import Conductor.Test.APIRequests, only: [as: 3, call_tool: 3, clock_fact: 0]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    :ok = clock_fact()
    {:ok, %{tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}}
  end

  # Both scenarios

  defwhen ~r/^the TechLead calls the tool put_in_draft for the Card\z/,
          _,
          %{card: card, tech_lead: tech_lead} do
    put_in_draft(tech_lead, card)
    :ok
  end

  # Scenario: A Card with no Out of Scope stays off the Board

  defgiven ~r/^a Card on no board, whose text has each required section but "### (?<section>.+)"\z/,
           %{section: section},
           _ do
    {:ok, %{card: card_off_board(CardText.valid(drop: section))}}
  end

  defthen ~r/^the Card is on no board\z/, _, %{card: card} do
    assert Twin.column(card) == nil
    :ok
  end

  defthen ~r/^the Action log shows put_in_draft "(?<result>.+)"\z/,
          %{result: result},
          %{card: card, tech_lead: tech_lead} do
    assert results(tech_lead, card) == [{"put_in_draft", result}]
    :ok
  end

  # Scenario: A Card that keeps each rule goes into Draft

  defgiven ~r/^a Card on no board, whose text keeps each rule of the Card spec\z/, _, _ do
    {:ok, %{card: card_off_board(CardText.valid())}}
  end

  defthen ~r/^the Card is in Draft on its board\z/, _, %{card: card} do
    assert Twin.column(card) == "Draft"
    :ok
  end

  # Success Criteria, Many: the TechLead reads each broken rule, up to a Card with every section missing.
  test "the TechLead reads each broken rule of a Card in the Action log", %{tech_lead: tech_lead} do
    two = CardText.valid(drop: "Out of Scope", put: %{"Audit" => "- **Gaps:** None."})
    card = card_off_board(two)
    put_in_draft(tech_lead, card)

    assert results(tech_lead, card) == [
             {"put_in_draft",
              "stopped: Card spec: no section ### Out of Scope; the Audit has no line that starts with Reuse: " <>
                "(the answers to the reuse rule)"}
           ]

    card = card_off_board("No section.")
    put_in_draft(tech_lead, card)
    assert [{"put_in_draft", "stopped: Card spec: " <> problems}] = results(tech_lead, card)

    assert String.split(problems, "; ") == [
             "no section ### Now We Can or ### What It Removes",
             "no section ### Why It Matters",
             "no section ### Story",
             "no section ### Success Criteria",
             "no section ### Audit",
             "no section ### Enforced Rules",
             "no section ### Implementation Plan",
             "no section ### Out of Scope"
           ]
  end

  defp card_off_board(text) do
    card = Twin.add_card()
    Twin.write_card(card, text)
    Twin.take_off_board(card)
    card
  end

  defp put_in_draft(tech_lead, card) do
    assert %{"isError" => false} = call_tool(tech_lead, "put_in_draft", %{card: card})
    Oban.drain_queue(queue: :default)
  end

  # Each Command of the Action log of `card` with its result, as the TechLead reads them.
  defp results(tech_lead, card) do
    assert %{"isError" => false, "content" => [%{"text" => text}]} =
             call_tool(tech_lead, "action_log", %{card: card})

    for action <- Jason.decode!(text)["actions"], do: {action["command"], action["result"]}
  end
end
