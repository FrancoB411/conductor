defmodule Conductor.Inputs.API.ToolPolicyRoutesTest do
  # conductor#72: the replies of the hook routes and of the Command grant that the scenarios do not reach: each request
  # that does nothing names why, and the withdraw ends the grants on both paths of the Owner's line.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Ecto.Query, only: [from: 2]
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Core.Facts.Card
  alias Conductor.Inputs.API.HookRoute
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.GrantUse
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Scope
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    conn = build_conn()

    {:ok,
     owner: as(conn, LinuxUserHeader.owner(), nil),
     tech_lead: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())}
  end

  defp post_json(conn, path, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, Jason.encode!(params))
  end

  defp grant(conn, line), do: post_json(conn, "/api/commands/grant", %{"line" => line})

  test "a request that the hook routes cannot read names why", %{tech_lead: tech_lead} do
    assert json_response(post_json(tech_lead, "/api/hooks/pre_tool_use", %{}), 422)["reason"] =~
             "tool_name"

    assert json_response(post_json(tech_lead, "/api/hooks/user_prompt_submit", %{}), 422)[
             "reason"
           ] =~ "prompt"

    assert json_response(post_json(tech_lead, "/api/hooks/no_such_hook", %{}), 404)["reason"] =~
             "no hook named no_such_hook"

    assert json_response(get(tech_lead, "/api/hooks/pre_tool_use"), 405)["reason"] =~ "POST"
  end

  test "a tool call with no tool input names no command a rule refuses", %{tech_lead: tech_lead} do
    reply = post_json(tech_lead, "/api/hooks/pre_tool_use", %{"tool_name" => "Bash"})
    assert json_response(reply, 200) == %{"decision" => "allow"}
  end

  test "a Role that runs no session may not run a command" do
    conn = system_hook("pre_tool_use", %{"tool_name" => "Bash"})
    assert json_response(conn, 403)["reason"] =~ "system may not run_command"
  end

  # conductor#81: the Owner has no session, so its session start writes the settings and gives no context; a Role with
  # no session starts no subagent.
  test "the Owner's session start gives no context, and the system may not start a subagent", %{
    owner: owner
  } do
    reply = post_json(owner, "/api/hooks/session_start", %{"session_id" => "s1"})
    assert json_response(reply, 200) == %{"settings" => "handed"}

    conn = system_hook("subagent_start", %{"agent_id" => "a1"})
    assert json_response(conn, 403)["reason"] =~ "system may not start_subagent"
  end

  # The hook `name` with `params`, sent straight to the route with the Scope of the system, which runs no session.
  defp system_hook(name, params) do
    :post
    |> Plug.Test.conn("/hooks/" <> name, params)
    |> Map.put(:path_params, %{"name" => name})
    |> assign(:scope, Scope.system())
    |> HookRoute.call([])
  end

  test "a Card with no Card Fact has no labels, so no label removal on it meets the rule", %{
    tech_lead: tech_lead
  } do
    card = card_in("Build")
    assert StateKeeper.card(card) == nil
    [repo, number] = String.split(card, "#")

    call = %{
      "tool_name" => "mcp__gitea__issue_write",
      "tool_input" => %{"method" => "remove_label", "repo" => repo, "issue_number" => number}
    }

    assert json_response(post_json(tech_lead, "/api/hooks/pre_tool_use", call), 200) == %{
             "decision" => "allow"
           }
  end

  # conductor#126: the API adds the file facts to an Engineer's file call, and the locked files come from the Card's
  # Implementation Plan. The test Engineer counts each path as a tracked file of the clone.
  test "an Engineer's edit of a locked file is refused until the Card's Implementation Plan names it",
       %{
         tech_lead: tech_lead
       } do
    card = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
    edit = %{"tool_name" => "Edit", "tool_input" => %{"file_path" => "AGENTS.md"}}

    assert %{"decision" => "deny", "rule" => "locked_file"} =
             json_response(post_json(engineer, "/api/hooks/pre_tool_use", edit), 200)

    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: "### Implementation Plan\n- `AGENTS.md`: a link.\n"
      })

    assert json_response(post_json(engineer, "/api/hooks/pre_tool_use", edit), 200) == %{
             "decision" => "allow"
           }

    # The TechLead runs in no clone: no file rule meets its edit.
    assert json_response(post_json(tech_lead, "/api/hooks/pre_tool_use", edit), 200) == %{
             "decision" => "allow"
           }
  end

  # conductor#126: a file tool's call with no path names no file, so the API adds no file facts and no file rule meets
  # it. Claude Code itself rejects such a call.
  test "an Engineer's file call with no path meets no file rule" do
    card = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

    edit = %{"tool_name" => "Edit", "tool_input" => %{"old_string" => "a"}}

    assert json_response(post_json(engineer, "/api/hooks/pre_tool_use", edit), 200) == %{
             "decision" => "allow"
           }
  end

  # conductor#350: an Engineer's comment gets the mark from=engineer; the TechLead's comment stays as it is, so it
  # reaches the Engineer.
  test "only an Engineer's comment write gets the mark, and a caller without answer=claude_code reads it as input",
       %{tech_lead: tech_lead} do
    card = card_in("Build")
    [repo, number] = String.split(card, "#")
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

    input = %{
      "method" => "add_comment",
      "repo" => repo,
      "issue_number" => number,
      "body" => "Hi."
    }

    call = %{"tool_name" => "mcp__gitea__issue_write", "tool_input" => input}

    assert json_response(post_json(engineer, "/api/hooks/pre_tool_use", call), 200) == %{
             "decision" => "allow",
             "input" => %{input | "body" => "Hi.\n\n<!-- from=engineer -->"}
           }

    assert json_response(post_json(tech_lead, "/api/hooks/pre_tool_use", call), 200) == %{
             "decision" => "allow"
           }
  end

  # conductor#126: each session start hands the write of the session's settings.
  test "an Engineer's session start hands write_settings with the live grants and the locked files",
       %{
         owner: owner
       } do
    card = card_in("Build")
    account = Scope.for_engineer(card).account
    :ok = StateKeeper.update(%Card{card: card, body: "### Implementation Plan\n- `PHOENIX.md`\n"})
    json_response(grant(owner, "the engineer of #{card} may push the branch to master once"), 201)
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
    start = %{"session_id" => "s1", "source" => "clear"}

    reply = post_json(engineer, "/api/hooks/session_start", start)
    # The reply gives the Engineer its task again (conductor#81).
    assert %{"hookSpecificOutput" => %{"hookEventName" => "SessionStart"}} =
             json_response(reply, 200)

    fingerprint = "#{account}:session-start-s1-#{StateKeeper.now()}"

    assert [
             %{
               "lifted" => ["push_master"],
               "locked" => ["AGENTS.md", "engineering-guidelines.md"]
             }
           ] =
             Repo.all(
               from(job in Oban.Job,
                 where: fragment("json_extract(?, '$.fingerprint')", job.args) == ^fingerprint,
                 select: job.args
               )
             )
  end

  test "the use of a grant on a Gitea tool records the tool and its input", %{
    owner: owner,
    tech_lead: tech_lead
  } do
    card = card_in("Build")
    :ok = StateKeeper.update(%Card{card: card, labels: ["change/irreversible"]})
    [repo, number] = String.split(card, "#")

    assert %{"granted" => %{"id" => id}} =
             json_response(grant(owner, "remove Irreversible from #{card}"), 201)

    input = %{"method" => "remove_label", "repo" => repo, "issue_number" => number}
    call = %{"tool_name" => "mcp__gitea__issue_write", "tool_input" => input}
    reply = post_json(tech_lead, "/api/hooks/pre_tool_use", call)
    assert json_response(reply, 200)["decision"] == "allow"

    command = "mcp__gitea__issue_write #{Jason.encode!(input)}"

    assert [%{tool: "mcp__gitea__issue_write", command: ^command}] =
             Repo.all(from(use in GrantUse, where: use.grant_id == ^id))
  end

  test "the Command grant names a missing line and a line that names no grant", %{owner: owner} do
    assert json_response(post_json(owner, "/api/commands/grant", %{}), 422)["reason"] =~
             "parameter line"

    assert json_response(grant(owner, "please look at it"), 422)["reason"] =~ "names no grant"
  end

  test "the Owner's withdraw ends the live grants, from the terminal and from the TechLead's chat",
       %{
         owner: owner,
         tech_lead: tech_lead
       } do
    json_response(grant(owner, "the tech lead may push the vault to master 3 times"), 201)

    assert %{"withdrawn" => [%{"rule" => "push_master"}]} =
             json_response(grant(owner, "withdraw the grants of the tech lead"), 200)

    json_response(grant(owner, "the tech lead may push the vault to master once"), 201)

    chat = %{"prompt" => "withdraw the grants of the tech lead"}

    assert %{"withdrawn" => [%{"rule" => "push_master"}]} =
             json_response(post_json(tech_lead, "/api/hooks/user_prompt_submit", chat), 200)

    push = %{"tool_name" => "Bash", "tool_input" => %{"command" => "git push origin master"}}

    assert json_response(post_json(tech_lead, "/api/hooks/pre_tool_use", push), 200)["decision"] ==
             "deny"
  end

  test "a line of the TechLead's chat that names no grant grants nothing, and says why", %{
    tech_lead: tech_lead
  } do
    chat = %{"prompt" => "please review conductor#72"}

    assert %{"granted" => nil, "reason" => reason} =
             json_response(post_json(tech_lead, "/api/hooks/user_prompt_submit", chat), 200)

    assert reason =~ "names no grant"
  end

  test "with answer=claude_code, a deny is the output of a Claude Code hook, with the use line as its reason",
       %{
         tech_lead: tech_lead
       } do
    push = %{"tool_name" => "Bash", "tool_input" => %{"command" => "git push origin master"}}
    plain = json_response(post_json(tech_lead, "/api/hooks/pre_tool_use", push), 200)

    assert json_response(
             post_json(tech_lead, "/api/hooks/pre_tool_use?answer=claude_code", push),
             200
           ) ==
             %{
               "hookSpecificOutput" => %{
                 "hookEventName" => "PreToolUse",
                 "permissionDecision" => "deny",
                 "permissionDecisionReason" => plain["use"]
               }
             }
  end
end
