defmodule Conductor.Inputs.API.PermissionDeniedRouteTest do
  # conductor#222: the replies of the route of a refusal by the AI Coding Tool's guard that the scenario does not
  # reach. A report that the route cannot read names why, only the Engineer of a Card reports one, and a reply says
  # why a refusal starts no Wait.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import ExUnit.CaptureLog, only: [capture_log: 1]
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Core.Facts.Card
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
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
    {:ok, engineer: as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))}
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

  test "a Wait starts once, and each refusal that starts none says why", %{engineer: engineer} do
    assert json_response(report(engineer, @refusal), 201) == %{"recorded" => true}

    assert json_response(report(engineer, @refusal), 200) == %{
             "recorded" => false,
             "why" => "the same call on the same commit of the Card waits already"
           }

    # A call of another tool goes as the tool and its input.
    other = %{@refusal | "tool_name" => "WebFetch", "tool_input" => %{"url" => "https://x.test"}}

    assert json_response(report(engineer, other), 200)["why"] ==
             "no line of the Card names the call"

    # A report with no tool input goes as the tool alone.
    bare = Map.delete(@refusal, "tool_input")

    assert json_response(report(engineer, bare), 200)["why"] ==
             "no line of the Card names the call"
  end

  test "a refusal that the StateKeeper cannot record answers 503", %{engineer: engineer} do
    Repo.query!("""
    CREATE TRIGGER refusals_busy BEFORE INSERT ON refusals
    BEGIN SELECT RAISE(ABORT, 'database is busy'); END
    """)

    capture_log(fn ->
      assert json_response(report(engineer, @refusal), 503)["reason"] =~ "could not record"
    end)
  end
end
