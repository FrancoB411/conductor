defmodule Conductor.Inputs.API.PermissionDeniedRouteTest do
  # conductor#222, conductor#512: the replies of the route of a refusal by the AI Coding Tool's guard that the
  # scenarios do not reach. A report that the route cannot read names why, only the Engineer of a Card reports one, and
  # the route records each refusal as one hook of the Engineer's session.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1, clock_fact: 0]

  alias Conductor.Core.Facts.Card
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  @refusal %{
    "tool_name" => "Bash",
    "tool_input" => %{"command" => "npm install left-pad"},
    "reason" => "[Undermining Oversight]"
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    card = card_in("Build")
    body = "- The Engineer installs the npm package `left-pad`.\n"
    :ok = StateKeeper.update(%Card{card: card, body: body, state: "open"})

    {:ok,
     card: card,
     engineer: as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))}
  end

  defp report(conn, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/hooks/permission_denied", Jason.encode!(params))
  end

  test "a report with no tool name or no reason names what the route needs", %{engineer: engineer} do
    for params <- [%{}, Map.delete(@refusal, "reason"), Map.delete(@refusal, "tool_name")] do
      assert json_response(report(engineer, params), 422)["reason"] =~
               "needs the fields tool_name and reason"
    end
  end

  test "only the Engineer of a Card reports a refusal of its guard" do
    tech_lead = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())

    assert json_response(report(tech_lead, @refusal), 403)["reason"] =~
             "only the Engineer of a Card reports"
  end

  # conductor#512: the route records the refusal as one hook of the Engineer's session, with its sequence number, and
  # the Engineer's state holds the refused call.
  test "a refusal is one hook of the Engineer's session, and the Engineer's state holds the call",
       %{
         engineer: engineer,
         card: card
       } do
    clock_fact()

    assert %{"recorded" => %{"hook" => "PermissionDenied", "seq" => 1}} =
             json_response(report(engineer, @refusal), 200)

    assert %{stuck: :newest, refused: %{command: "npm install left-pad", tool: "Bash"}} =
             StateKeeperReads.session(card)

    # A call of another tool goes as the tool and its input, and a report with no tool input as the tool alone.
    other = %{@refusal | "tool_name" => "WebFetch", "tool_input" => %{"url" => "https://x.test"}}
    assert %{"recorded" => %{"seq" => 2}} = json_response(report(engineer, other), 200)
    assert StateKeeperReads.session(card).refused.command == ~s(WebFetch {"url":"https://x.test"})

    assert %{"recorded" => %{"seq" => 3}} =
             json_response(report(engineer, Map.delete(@refusal, "tool_input")), 200)

    assert StateKeeperReads.session(card).refused.command == "Bash {}"
  end
end
