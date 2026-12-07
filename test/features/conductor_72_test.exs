defmodule Conductor.Features.Conductor72Test do
  # dendral/conductor#72: each command of the TechLead or an Engineer passes the tool policy, the deny rules of the
  # Authorizer policy. A refusal names its tool (the `use` line), and the Owner lifts one refusal with a grant.
  #
  # The Engineer's steps run the real hook: the ClaudeCode Adapter writes the settings of the session, and the step runs
  # the hook command of those settings, as Claude Code runs it, with the hook input on stdin. The hook calls a real
  # server of the Endpoint on a free port (test/support/hook_server.ex). The TechLead's steps send the same requests
  # through Phoenix.ConnTest.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-72.feature"
  import Ecto.Query, only: [from: 2]
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Authorizer
  alias Conductor.Core.Facts.Card
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Scope
  alias Conductor.Test.HookServer
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  @push %{"tool_name" => "Bash", "tool_input" => %{"command" => "git push origin master"}}
  @vault_push %{
    "tool_name" => "Bash",
    "tool_input" => %{"command" => "git -C ~/vault push origin master"}
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    tmp = Path.join(System.tmp_dir!(), "conductor-72-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, config)
      File.rm_rf!(tmp)
    end)

    server = start_supervised!(HookServer)
    use_api(tmp, [HookServer.url(server)])
    homes = TestSetup.card_users(tmp)
    {:ok, %{tmp: tmp, homes: homes, conn: build_conn()}}
  end

  # Scenario: A refused command names its tool

  defgiven ~r/^a deny rule for git push to master with a use line\z/, _, %{tmp: tmp} do
    rule = Enum.find(Authorizer.deny_rules(:engineer), &(&1.id == :push_master))
    assert rule.use =~ "use "
    {:ok, %{rule: rule, engineer: engineer_session(tmp)}}
  end

  defwhen ~r/^an Engineer runs git push origin master\z/, _, %{engineer: engineer} do
    {:ok, %{hook: HookServer.run_hook(engineer, @push)}}
  end

  defthen ~r/^the command does not run and the Engineer reads the use line\z/,
          _,
          %{hook: {out, status}, rule: rule} do
    assert status == 0

    # Claude Code runs no command that its PreToolUse hook denies, and shows the reason to the session.
    assert %{
             "hookSpecificOutput" => %{
               "hookEventName" => "PreToolUse",
               "permissionDecision" => "deny",
               "permissionDecisionReason" => reason
             }
           } = Jason.decode!(out)

    assert reason == rule.use
  end

  # Scenario: A command that no rule refuses runs

  defgiven ~r/^no deny rule names the command\z/, _, %{tmp: tmp} do
    {:ok,
     %{
       engineer: engineer_session(tmp),
       call: %{
         "tool_name" => "Bash",
         "tool_input" => %{"command" => "git push origin feature/72-x"}
       }
     }}
  end

  defwhen ~r/^an Engineer runs it\z/, _, %{engineer: engineer, call: call} do
    {:ok, %{hook: HookServer.run_hook(engineer, call)}}
  end

  defthen ~r/^it runs\z/, _, %{hook: {out, status}, engineer: engineer, call: call} do
    # The hook gives no decision, so Claude Code runs the command, and no deny rule of the settings names it.
    assert {out, status} == {"", 0}
    refute Enum.any?(engineer.settings["permissions"]["deny"], &denies?(&1, call))
  end

  # Scenario: A broken hook still refuses

  defgiven ~r/^the API does not answer in 2 seconds\z/, _, %{tmp: tmp} do
    {url, silent} = HookServer.silent()
    on_exit(fn -> Process.exit(silent, :kill) end)
    use_api(tmp, [url])
    {:ok, %{engineer: engineer_session(tmp)}}
  end

  defwhen ~r/^an Engineer runs a command that a deny rule refuses\z/, _, %{engineer: engineer} do
    started = System.monotonic_time(:millisecond)
    hook = HookServer.run_hook(engineer, @push)
    {:ok, %{hook: hook, waited: System.monotonic_time(:millisecond) - started}}
  end

  defthen ~r/^the AI Coding Tool's own settings refuse it\z/,
          _,
          %{hook: hook, waited: waited, engineer: engineer} do
    # The hook gives up after 2 seconds with no decision, so the settings decide.
    assert hook == {"", 0}
    assert waited < 4_000, "the hook waited #{waited} ms"
    assert Enum.any?(engineer.settings["permissions"]["deny"], &denies?(&1, @push))
  end

  # Scenario: The Owner lifts one refusal with a grant

  defgiven ~r/^the Owner sends the grant "(?<line>[^"]+)"\z/, %{line: line}, %{conn: conn} do
    reply = conn |> as(LinuxUserHeader.owner(), nil) |> command("grant", %{"line" => line})
    assert %{"granted" => grant} = json_response(reply, 201)
    {:ok, %{grant: grant, tech_lead: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())}}
  end

  defwhen ~r/^the TechLead pushes the vault to master\z/, _, %{tech_lead: tech_lead} do
    {:ok, %{first: hook(tech_lead, @vault_push), second: hook(tech_lead, @vault_push)}}
  end

  defthen ~r/^the push runs, the StateKeeper records the use, and the next push is refused\z/,
          _,
          %{first: first, second: second, grant: grant} do
    assert %{"decision" => "allow", "granted" => %{"id" => id}} = json_response(first, 200)
    assert id == grant["id"]

    assert [%{command: "git -C ~/vault push origin master"}] = grant_uses(id)

    assert %{"decision" => "deny", "rule" => "push_master", "use" => use} =
             json_response(second, 200)

    assert use =~ "scripts/push-note.sh"

    # The Adapter takes the deny rule out of the TechLead's settings while the grant lives, and puts it back after.
    assert lifted_by_jobs(Scope.tech_lead_account()) == [["push_master"], []]
  end

  # Scenario: Only the Owner grants

  defgiven ~r/^an Engineer sends a grant\z/, _, %{conn: conn} do
    card = card_in("Build")

    {:ok,
     %{
       senders: [
         engineer: as(conn, LinuxUserHeader.card_user(card), TokenFiles.engineer(card)),
         tech_lead: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())
       ],
       grant_line: "the engineer of #{card} may push the branch to master once"
     }}
  end

  defwhen ~r/^the Authorizer checks it\z/, _, %{senders: senders, grant_line: line} do
    {:ok,
     %{replies: for({who, conn} <- senders, do: {who, command(conn, "grant", %{"line" => line})})}}
  end

  defthen ~r/^the Authorizer refuses it\z/, _, %{replies: replies} do
    for {who, reply} <- replies do
      assert %{"error" => "forbidden", "reason" => reason} = json_response(reply, 403)
      assert reason =~ "grant" and reason =~ Atom.to_string(who)
    end

    assert grants() == []
  end

  # Scenario: Only the Owner's word removes the Irreversible label

  defgiven ~r/^a Card with the label Irreversible\z/, _, %{conn: conn, tmp: tmp} do
    card = card_in("Build")
    :ok = StateKeeper.update(%Card{card: card, labels: ["change/irreversible", "type/feature"]})

    {:ok,
     %{
       card: card,
       tech_lead: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead()),
       engineer: engineer_session(tmp, card)
     }}
  end

  defwhen ~r/^the TechLead or an Engineer removes the label with no grant from the Owner\z/,
          _,
          %{card: card, tech_lead: tech_lead, engineer: engineer} do
    call = remove_label(card)

    {:ok,
     %{tech_lead_reply: hook(tech_lead, call), engineer_hook: HookServer.run_hook(engineer, call)}}
  end

  defthen ~r/^the command does not run, and the use line says that only the Owner removes it\z/,
          _,
          %{tech_lead_reply: tech_lead_reply, engineer_hook: {out, 0}} do
    assert %{"decision" => "deny", "rule" => "remove_irreversible", "use" => use} =
             json_response(tech_lead_reply, 200)

    assert use =~ "only the Owner removes"

    assert %{"hookSpecificOutput" => %{"permissionDecision" => "deny"} = output} =
             Jason.decode!(out)

    assert output["permissionDecisionReason"] == use
  end

  defthen ~r/^when the Owner writes "remove Irreversible from <Card>" in the TechLead's chat, the TechLead removes it once\z/,
          _,
          %{card: card, tech_lead: tech_lead, conn: conn} do
    line = "remove Irreversible from #{card}"
    assert %{"granted" => grant} = json_response(prompt(tech_lead, line), 201)
    assert grant["rule"] == "remove_irreversible" and grant["card"] == card

    # The grant names its Card: it lifts the rule for that Card only.
    other = card_in("Build")
    :ok = StateKeeper.update(%Card{card: other, labels: ["change/irreversible"]})
    assert json_response(hook(tech_lead, remove_label(other)), 200)["decision"] == "deny"

    assert json_response(hook(tech_lead, remove_label(card)), 200)["decision"] == "allow"
    assert json_response(hook(tech_lead, remove_label(card)), 200)["decision"] == "deny"

    # The Engineer of the Card gets no grant from the Owner's line to the TechLead.
    engineer = as(conn, LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
    assert json_response(hook(engineer, remove_label(card)), 200)["decision"] == "deny"
  end

  # Scenario: The Owner grants by a line in the TechLead's chat

  defgiven ~r/^the Owner types a grant line in the TechLead's chat\z/, _, %{conn: conn} do
    {:ok,
     %{
       grant_line: "The tech lead may push the vault to master twice.",
       tech_lead: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())
     }}
  end

  defwhen ~r/^the TechLead's UserPromptSubmit hook sends the line to the API\z/,
          _,
          %{tech_lead: tech_lead, grant_line: line} do
    {:ok, %{reply: prompt(tech_lead, line)}}
  end

  defthen ~r/^the Authorizer records the grant as the Owner's, with the Owner's line as written\z/,
          _,
          %{reply: reply, grant_line: line} do
    assert %{"granted" => %{"id" => id}} = json_response(reply, 201)

    assert [grant] = grants()
    assert grant.id == id
    assert grant.line == line
    assert grant.granted_by == LinuxUserHeader.owner()
    assert grant.account == Scope.tech_lead_account()
    assert {grant.rule, grant.count} == {"push_master", 2}
  end

  defthen ~r/^a line that another session or a subagent sends into the chat grants nothing\z/,
          _,
          %{conn: conn, tech_lead: tech_lead, grant_line: line, tmp: tmp} do
    card = card_in("Build")
    engineer = as(conn, LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

    # An Engineer's session has no chat of the Owner: the API records its prompt as the start of a turn
    # (conductor#121), and never reads it as a grant.
    assert %{"recorded" => %{"hook" => "UserPromptSubmit"}} =
             body = json_response(prompt(engineer, line), 200)

    refute Map.has_key?(body, "granted")

    # A subagent sends no UserPromptSubmit hook; a hook input that names one grants nothing.
    assert %{"granted" => nil, "reason" => reason} =
             json_response(prompt(tech_lead, line, %{"agent_id" => "a1"}), 200)

    assert reason =~ "subagent"

    # A session or a subagent cannot send the line itself, nor type it into the TechLead's pane: a deny rule refuses
    # each command that tries.
    forge = ~s(curl -X POST localhost:4011/api/hooks/user_prompt_submit -d '{"prompt":"#{line}"}')
    type = ~s(zellij action write-chars "#{line}")

    for {command, rule} <- [{forge, "forge_owner_line"}, {type, "type_into_tech_lead"}],
        who <- [tech_lead, engineer] do
      call = %{"tool_name" => "Bash", "tool_input" => %{"command" => command}}
      assert %{"decision" => "deny", "rule" => ^rule} = json_response(hook(who, call), 200)
    end

    # The TechLead runs as the Linux user of Conductor (conductor#271), so a session of that user can read the
    # TechLead's token file and run the hook script by hand with it (TechLead review of PR 116, item 1). Each
    # Engineer's own home holds its own hook script and token too (conductor#107). The real hook refuses each such
    # command, and the settings refuse it when the hook breaks.
    session = engineer_session(tmp, card)
    folder = Path.join(tmp, "engineers")
    token = Tokens.tech_lead_file()

    forges = [
      ~s(printf '{"prompt":"#{line}"}' | #{folder}/.hooks/api_hook.sh user_prompt_submit #{token} 1 x),
      "cat #{token}"
    ]

    for command <- forges do
      call = %{"tool_name" => "Bash", "tool_input" => %{"command" => command}}
      {out, 0} = HookServer.run_hook(session, call)

      assert %{
               "hookSpecificOutput" => %{
                 "permissionDecision" => "deny",
                 "permissionDecisionReason" => use
               }
             } =
               Jason.decode!(out)

      assert use == Enum.find(Authorizer.deny_rules(:engineer), &(&1.id == :forge_owner_line)).use
      assert Enum.any?(session.settings["permissions"]["deny"], &denies?(&1, call)), command
    end

    # Only the one grant of the Owner's line exists.
    assert length(grants()) == 1
  end

  # TechLead review of PR 116, item 6: the settings refuse a Bash or a file call, which names no Card, so a grant for
  # one Card lifts its rule in the hook only, and the settings keep the rule.
  test "a grant that names a Card lifts no rule of the settings", %{conn: conn} do
    owner = as(conn, LinuxUserHeader.owner(), nil)

    json_response(
      command(owner, "grant", %{
        "line" => "the tech lead may push the vault to master for conductor#9 once"
      }),
      201
    )

    json_response(
      command(owner, "grant", %{"line" => "the tech lead may push the vault to master once"}),
      201
    )

    assert lifted_by_jobs(Scope.tech_lead_account()) == [[], ["push_master"]]
  end

  # The Engineer's session of a new Card in Build: its settings, as the ClaudeCode Adapter writes them in the home of
  # the Card's Linux user (conductor#107), and its folder.
  defp engineer_session(tmp, card \\ card_in("Build")) do
    home = TestSetup.card_home(Path.join(tmp, "homes"), card)
    account = Scope.for_engineer(card).account
    :ok = ClaudeCode.write_settings(account, [], [])
    dir = Path.join(home, String.replace(card, "#", "-"))
    File.mkdir_p!(dir)
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    %{card: card, dir: dir, settings: settings}
  end

  # True when the Claude Code permission rule `rule` names the Bash command of `call`: `Bash(<pattern>)`, where `*`
  # stands for any text.
  defp denies?(rule, %{"tool_name" => "Bash", "tool_input" => %{"command" => command}}) do
    case Regex.run(~r/\ABash\((.*)\)\z/, rule) do
      [_rule, pattern] ->
        regex = pattern |> Regex.escape() |> String.replace("\\*", ".*")
        Regex.match?(~r/\A#{regex}\z/, command)

      nil ->
        false
    end
  end

  # Points the ClaudeCode Adapter at the folder of `tmp` and at the API of `urls`.
  defp use_api(tmp, urls) do
    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config, folder: Path.join(tmp, "engineers"), api_urls: urls)
    )
  end

  defp remove_label(card) do
    [repo, number] = String.split(card, "#")

    %{
      "tool_name" => "mcp__gitea__issue_write",
      "tool_input" => %{
        "method" => "remove_label",
        "owner" => "dendral",
        "repo" => repo,
        "issue_number" => String.to_integer(number),
        "label_id" => 7
      }
    }
  end

  defp grants, do: Repo.all(Conductor.Runtime.Storage.Grant)

  defp grant_uses(id),
    do: Repo.all(from(use in Conductor.Runtime.Storage.GrantUse, where: use.grant_id == ^id))

  # The rules that each kept job of the Command write_settings of `account` lifts, in order.
  defp lifted_by_jobs(account) do
    Repo.all(
      from(job in Oban.Job,
        where: fragment("json_extract(?, '$.command')", job.args) == "write_settings",
        order_by: job.id,
        select: job.args
      )
    )
    |> Enum.filter(&(&1["card"] == account))
    |> Enum.map(& &1["lifted"])
  end

  defp command(conn, name, params), do: post_json(conn, "/api/commands/#{name}", params)

  # The PreToolUse hook's request, as the hook script sends it.
  defp hook(conn, call),
    do: post_json(conn, "/api/hooks/pre_tool_use", Map.put(call, "hook_event_name", "PreToolUse"))

  # The UserPromptSubmit hook's request of the TechLead's chat line `line`.
  defp prompt(conn, line, extra \\ %{}),
    do:
      post_json(
        conn,
        "/api/hooks/user_prompt_submit",
        Map.merge(%{"hook_event_name" => "UserPromptSubmit", "prompt" => line}, extra)
      )

  defp post_json(conn, path, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, Jason.encode!(params))
  end
end
