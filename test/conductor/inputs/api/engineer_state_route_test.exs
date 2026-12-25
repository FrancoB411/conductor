defmodule Conductor.Inputs.API.EngineerStateRouteTest do
  # conductor#121: the hook route hands each hook of a session to the EngineerState Sensor. The replies and the records
  # that the scenarios do not reach: the TechLead's session, the Owner, a refused reply, a hook with no name, and an
  # Engineer's prompt that names a grant.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1, clock_fact: 0]

  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = clock_fact()
    card = card_in("Build")

    {:ok,
     card: card,
     engineer: as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card)),
     tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead()),
     owner: as(build_conn(), LinuxUserHeader.owner(), nil)}
  end

  defp hook(conn, name, input) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/hooks/#{name}?answer=claude_code", Jason.encode!(input))
  end

  defp prompt(text), do: %{"hook_event_name" => "UserPromptSubmit", "prompt" => text}

  test "an Engineer's prompt is recorded with its sender, and never grants", %{
    card: card,
    engineer: engineer
  } do
    reply =
      hook(
        engineer,
        "user_prompt_submit",
        prompt("the engineer of #{card} may push the branch to master once")
      )

    assert %{"recorded" => %{"session" => ^card, "hook" => "UserPromptSubmit", "seq" => 1}} =
             body = json_response(reply, 200)

    refute Map.has_key?(body, "granted")
    assert %{hook: "UserPromptSubmit", from: "owner"} = StateKeeperReads.session(card)
  end

  # conductor#764: a prompt of the older session of a Card, which arrives after the first hook of the newer one.
  test "a late prompt of an older session is taken, and nothing is recorded", %{
    card: card,
    engineer: engineer
  } do
    for id <- ["older", "newer"],
        do: hook(engineer, "user_prompt_submit", Map.put(prompt("Go."), "session_id", id))

    before = StateKeeperReads.session(card)
    late = hook(engineer, "user_prompt_submit", Map.put(prompt("Go on."), "session_id", "older"))
    assert json_response(late, 200) == %{"recorded" => nil}
    assert StateKeeperReads.session(card) == before
  end

  # conductor#650: the tool policy refuses an Engineer's question dialog, so its refused hook opens no dialog. The
  # TechLead still asks the Owner with the question tool.
  test "a question of the TechLead before its tool runs opens a dialog; an Engineer's refused question opens none",
       %{
         card: card,
         engineer: engineer,
         tech_lead: tech_lead
       } do
    ask = %{
      "hook_event_name" => "PreToolUse",
      "tool_name" => "AskUserQuestion",
      "tool_input" => %{"questions" => [%{"question" => "Which option?"}]}
    }

    assert %{
             "hookSpecificOutput" => %{
               "permissionDecision" => "deny",
               "permissionDecisionReason" => use
             }
           } =
             json_response(hook(engineer, "pre_tool_use", ask), 200)

    assert use =~ "Question:"

    refute match?(%{hook: "PreToolUse"}, StateKeeperReads.session(card))

    assert json_response(hook(tech_lead, "pre_tool_use", ask), 200)["decision"] == "allow"
    assert %{hook: "PreToolUse", text: "Which option?"} = StateKeeperReads.session(:tech_lead)
  end

  # conductor#564: a turn that ends on a lost login reaches the state of the session, which is then logged out.
  test "an Engineer's StopFailure of a lost login is recorded, and the session is logged out", %{
    card: card,
    engineer: engineer
  } do
    input = File.read!("test/fixtures/hooks/stop_failure_login.json") |> Jason.decode!()

    assert %{"recorded" => %{"session" => ^card, "hook" => "StopFailure"}} =
             json_response(hook(engineer, "stop_failure", input["input"]), 200)

    assert %{hook: "StopFailure", logged_out: true} = StateKeeperReads.session(card)
  end

  test "the TechLead's hooks are recorded for its own session", %{tech_lead: tech_lead} do
    notice = %{"hook_event_name" => "Notification", "notification_type" => "permission_prompt"}

    assert %{"recorded" => %{"session" => "tech-lead", "hook" => "Notification"}} =
             json_response(hook(tech_lead, "notification", notice), 200)

    assert %{card: "tech-lead", hook: "Notification"} = StateKeeperReads.session(:tech_lead)
  end

  test "a reply that the scan refuses ends no turn", %{card: card, engineer: engineer} do
    json_response(hook(engineer, "user_prompt_submit", prompt("Go on.")), 200)

    stop = %{
      "hook_event_name" => "Stop",
      "last_assistant_message" => "I cloned https://bot:s3cretpw@gitea:3000/x.git",
      "stop_hook_active" => false
    }

    assert json_response(hook(engineer, "stop", stop), 200)["decision"] == "block"
    assert %{hook: "UserPromptSubmit", seq: 1} = StateKeeperReads.session(card)
  end

  test "Exceptions: the Owner has no session, a hook with no name and an unknown hook record nothing",
       %{
         card: card,
         owner: owner,
         engineer: engineer
       } do
    assert json_response(hook(owner, "notification", %{"hook_event_name" => "Notification"}), 403)

    assert json_response(hook(engineer, "notification", %{"message" => "no name"}), 422)["reason"] =~
             "hook_event_name"

    assert json_response(hook(engineer, "no_such_hook", prompt("Go on.")), 404)
    assert StateKeeperReads.session(card) == nil
  end

  test "Exceptions: a tool call of the Owner, who runs no session, is recorded for no session", %{
    owner: owner
  } do
    call = %{"hook_event_name" => "PreToolUse", "tool_name" => "Read", "tool_input" => %{}}
    assert json_response(hook(owner, "pre_tool_use", call), 200)["decision"] == "allow"
    assert StateKeeperReads.session(nil) == nil
  end

  test "Exceptions: before the first Clock Fact a hook is not recorded, and the reply says to send it again",
       %{
         card: card,
         engineer: engineer
       } do
    # A start of the StateKeeper has no Clock Fact until the Clock's first read.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, Conductor.Runtime.StateKeeper)

    {:ok, _pid} =
      Supervisor.restart_child(Conductor.WorkSupervisor, Conductor.Runtime.StateKeeper)

    # The StateKeeper starts with no Card (conductor#545); the Board Sensor reads the Card's column, which the
    # Authenticator reads for the Engineer's token.
    :ok =
      Conductor.Runtime.StateKeeper.update(%Conductor.Core.Facts.Column{
        card: card,
        column: "Build"
      })

    assert json_response(hook(engineer, "user_prompt_submit", prompt("Go on.")), 503)["reason"] =~
             "send the hook again"

    assert StateKeeperReads.session(card) == nil
    :ok = clock_fact()
  end
end
