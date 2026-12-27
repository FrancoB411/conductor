defmodule Conductor.Inputs.API.OutputScanRouteTest do
  # conductor#226: the replies of the routes of the scan of a reply and a tool output that the scenarios do not reach.
  # A clean reply passes, a reply after a refusal of the same turn passes, an Engineer's reply gets the secret scan but
  # not the reply rules of the TechLead, and a body that the route cannot read names why.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    card = card_in("Build")

    {:ok,
     tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead()),
     engineer: as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))}
  end

  defp hook(conn, name, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/hooks/#{name}?answer=claude_code", Jason.encode!(params))
  end

  defp stop(conn, reply, active \\ false),
    do: hook(conn, "stop", %{"last_assistant_message" => reply, "stop_hook_active" => active})

  test "a reply with no match passes", %{tech_lead: tech_lead, engineer: engineer} do
    reply = "card 226: A reply never holds a secret is merged. The backup runs at 3:00 AM EST."
    assert json_response(stop(tech_lead, reply), 200) == %{"checked" => true}
    assert json_response(stop(engineer, reply), 200) == %{"checked" => true}
  end

  test "a reply with a secret is refused by the pattern's name, never its value", %{
    engineer: engineer
  } do
    reply = "I cloned https://bot:s3cretpw@gitea:3000/x.git with Authorization: Bearer abc.def9"

    assert %{"decision" => "block", "reason" => reason} =
             json_response(stop(engineer, reply), 200)

    assert reason =~ "the password of a URL"
    assert reason =~ "a Bearer or Basic credential"
    refute reason =~ "s3cretpw"
    refute reason =~ "abc.def9"
  end

  test "the reply rules hold for the TechLead only", %{tech_lead: tech_lead, engineer: engineer} do
    reply = "card 222 is merged at 07:00 UTC."

    assert %{"reason" => reason} = json_response(stop(tech_lead, reply), 200)
    assert reason =~ "- time-zone:"
    assert reason =~ ~s(Found: "07:00 UTC")
    assert reason =~ "- card-title:"
    assert json_response(stop(engineer, reply), 200) == %{"checked" => true}
  end

  test "a reply written again after a refusal of the same turn passes", %{tech_lead: tech_lead} do
    assert json_response(stop(tech_lead, "TOKEN=abc123", true), 200)["checked"] == false

    waits = "The Card waits in Review."
    assert json_response(stop(tech_lead, waits), 200)["decision"] == "block"
    assert json_response(stop(tech_lead, waits, true), 200)["checked"] == false
  end

  # conductor#695: plug 1.21.0 reads 1 MB of a JSON body by default, and a refused body gets no scan.
  test "the scan reads a tool output of more than 1 MB", %{engineer: engineer} do
    output = %{"stdout" => String.duplicate("3 files changed\n", 200_000)}

    assert json_response(hook(engineer, "post_tool_use", %{"tool_response" => output}), 200) == %{
             "checked" => true
           }
  end

  test "a tool output past the 8 MB limit of a JSON body gets the status 413", %{
    engineer: engineer
  } do
    output = %{"stdout" => String.duplicate("3 files changed\n", 510_000)}

    assert_error_sent 413, fn ->
      hook(engineer, "post_tool_use", %{"tool_response" => output})
    end
  end

  test "a tool output with no match passes, and a JSON key of its form is no secret name", %{
    engineer: engineer
  } do
    output = %{"stdout" => "3 files changed", "input_tokens" => 120, "stderr" => ""}

    assert json_response(hook(engineer, "post_tool_use", %{"tool_response" => output}), 200) == %{
             "checked" => true
           }
  end

  test "a tool output with a secret tells the session never to show it", %{engineer: engineer} do
    output = %{"stdout" => "SECRET_KEY_BASE=q9w8e7r6", "stderr" => ""}

    assert %{"decision" => "block", "reason" => reason} =
             json_response(hook(engineer, "post_tool_use", %{"tool_response" => output}), 200)

    assert reason =~ "the value of a secret name"
    refute reason =~ "q9w8e7r6"
  end

  test "a tool output with no text, such as a number or a list of them, passes", %{
    engineer: engineer
  } do
    for output <- [42, [1, true, nil]] do
      reply = hook(engineer, "post_tool_use", %{"tool_response" => output})
      assert json_response(reply, 200) == %{"checked" => true}
    end
  end

  # Only the Owner, the TechLead and an Engineer sign in to the API, and the Authorizer lets each one scan. So the
  # refusal of a Role that may not scan is reached here with Conductor's own scope, which no request carries.
  test "a Role that may not scan gets 403 and the reason" do
    conn =
      build_conn(:post, "/api/hooks/stop", %{"last_assistant_message" => "ok"})
      |> Map.put(:path_params, %{"name" => "stop"})
      |> assign(:scope, Conductor.Scope.system())
      |> Conductor.Inputs.API.OutputScanRoute.call([])

    assert json_response(conn, 403)["reason"] =~ "the Role system may not scan_output"
  end

  test "a body that the route cannot read names why", %{tech_lead: tech_lead} do
    assert json_response(hook(tech_lead, "stop", %{}), 422)["reason"] =~ "last_assistant_message"
    assert json_response(hook(tech_lead, "post_tool_use", %{}), 422)["reason"] =~ "tool_response"
  end
end
