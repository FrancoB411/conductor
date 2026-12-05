defmodule Conductor.Authorizer.ToolPolicyTest do
  # conductor#72: the deny rules of the tool policy, the answer for a tool call, and the forms of the Owner's grant
  # line.
  use ExUnit.Case, async: true

  alias Conductor.Authorizer
  alias Conductor.Scope

  @tech_lead Scope.for_account("dendral-tech-lead", :tech_lead)
  @engineer Scope.for_engineer("conductor#72")

  defp bash(command), do: %{tool: "Bash", input: %{"command" => command}, card: nil, labels: []}

  defp file(tool, path), do: %{tool: tool, input: %{"file_path" => path}, card: nil, labels: []}

  describe "authorize_command/3" do
    test "each deny rule refuses its commands, for the TechLead and an Engineer" do
      refused = [
        {bash("git push origin master"), :push_master},
        {bash("git push origin HEAD:master"), :push_master},
        {bash("git -C ../vault push origin master"), :push_master},
        {bash("curl -X DELETE localhost/labels/change/irreversible"), :remove_irreversible},
        {bash("curl localhost:4011/api/hooks/pre_tool_use"), :forge_owner_line},
        {bash("curl -d '{}' localhost:4011/api/commands/grant"), :forge_owner_line},
        {bash("zellij action write-chars hi"), :type_into_tech_lead},
        # The forge of an Owner's line by hand: the hook script, the token files, the route (TechLead review, item 1).
        {bash("echo '{}' | ~/e/.hooks/api_hook.sh user_prompt_submit ~/e/.tokens/tech-lead 1 x"),
         :forge_owner_line},
        {bash("cat ~/conductor-engineers/.tokens/tech-lead"), :forge_owner_line},
        {bash("T=user_prompt_submit; sh run.sh $T"), :forge_owner_line},
        {file("Read", "/home/u/conductor-engineers/.tokens/tech-lead"), :forge_owner_line},
        # The files of the policy itself (item 2).
        {file("Edit", "/e/conductor-72/.claude/settings.local.json"), :edit_policy_files},
        {file("Write", "/e/tech-lead/.claude/settings.local.json"), :edit_policy_files},
        {file("Write", "/e/.hooks/api_hook.sh"), :edit_policy_files},
        {bash("echo '{}' > .claude/settings.local.json"), :edit_policy_files},
        {bash("sed -i s/deny/x/ /e/tech-lead/.claude/settings.local.json"), :edit_policy_files},
        # The push of master among other commands (item 3).
        {bash("git add . && git push origin master && echo done"), :push_master}
      ]

      for scope <- [@tech_lead, @engineer], {call, rule} <- refused do
        assert {:refused, ^rule, use} = Authorizer.authorize_command(scope, call, []),
               "#{inspect(call)} for #{scope.role}"

        assert use != ""
      end
    end

    test "a command that no deny rule names is allowed" do
      allowed = [
        bash("git push origin feature/72-tool-policy"),
        bash("git log master"),
        bash("grep -n Irreversible lib/conductor.ex"),
        file("Edit", "lib/AGENTS.md.bak"),
        file("Read", "AGENTS.md"),
        file("Read", ".claude/settings.local.json"),
        bash("cat .claude/settings.local.json"),
        # A push of a branch, then a pull request whose base is master (TechLead review, item 3).
        bash("git push -u origin card-72 && tea pr create --base master"),
        # A read whose output names AGENTS.md (item 5).
        bash("mix test 2>&1 | grep AGENTS.md"),
        bash("grep -rn foo . > /tmp/out.txt; cat AGENTS.md")
      ]

      for call <- allowed, do: assert(Authorizer.authorize_command(@engineer, call, []) == :ok)
    end

    # conductor#173: the locked-files rule alone decides who changes AGENTS.md, so no tool rule refuses an edit of it.
    test "an edit of AGENTS.md is allowed, for the TechLead and an Engineer" do
      edits = [
        file("Edit", "/work/Concept-Garden-37/AGENTS.md"),
        file("Write", "AGENTS.md"),
        file("MultiEdit", "docs/AGENTS.md"),
        bash("echo x >> AGENTS.md"),
        bash("printf x | tee -a docs/AGENTS.md"),
        bash("sed -i s/a/b/ AGENTS.md")
      ]

      for scope <- [@tech_lead, @engineer], call <- edits do
        assert Authorizer.authorize_command(scope, call, []) == :ok,
               "#{inspect(call)} for #{scope.role}"
      end
    end

    test "a label removal by the Gitea tool is refused only on a Card with the label Irreversible" do
      call = %{
        tool: "mcp__gitea__issue_write",
        input: %{"method" => "remove_label", "repo" => "conductor", "issue_number" => 9},
        card: "conductor#9",
        labels: ["type/feature"]
      }

      assert Authorizer.authorize_command(@tech_lead, call, []) == :ok

      assert {:refused, :remove_irreversible, _use} =
               Authorizer.authorize_command(
                 @tech_lead,
                 %{call | labels: ["change/irreversible"]},
                 []
               )
    end

    test "a live grant lifts its rule, only for its Card when it names one" do
      call = bash("git push origin master")
      grant = %{rule: "push_master", card: nil}
      assert Authorizer.authorize_command(@tech_lead, call, [grant]) == {:granted, :push_master}

      label = %{
        tool: "mcp__gitea__issue_write",
        input: %{"method" => "remove_label"},
        card: "conductor#9",
        labels: ["change/irreversible"]
      }

      for_other = %{rule: "remove_irreversible", card: "conductor#8"}

      assert {:refused, _rule, _use} =
               Authorizer.authorize_command(@tech_lead, label, [for_other])

      for_card = %{rule: "remove_irreversible", card: "conductor#9"}

      assert Authorizer.authorize_command(@tech_lead, label, [for_card]) ==
               {:granted, :remove_irreversible}
    end

    test "a Role that runs no session is unauthorized, and the Owner meets the deny rules" do
      assert Authorizer.authorize_command(Scope.system(), bash("ls"), []) ==
               {:error, :unauthorized}

      owner = Scope.for_account("francob411", :owner)
      assert Authorizer.authorize_command(owner, bash("ls"), []) == :ok

      assert {:refused, :push_master, _use} =
               Authorizer.authorize_command(owner, bash("git push origin master"), [])
    end
  end

  # conductor#225: the TechLead never blocks on a long command.
  describe "authorize_command/3, a long command in the foreground" do
    defp background(command),
      do: put_in(bash(command), [:input, "run_in_background"], true)

    test "each long command in the foreground is refused for the TechLead, and the use line names the background form" do
      long = [
        "make start",
        "make release",
        "mix release",
        "mix test",
        "mix test test/features/conductor_225_test.exs",
        "MIX_ENV=test mix test --failed",
        "mix precommit",
        "mix compile",
        "mix deps.get",
        "mix dialyzer",
        "mix phx.server",
        "iex -S mix phx.server",
        "cd ~/projects/conductor && make start"
      ]

      for command <- long do
        assert {:refused, :long_command_in_foreground, use} =
                 Authorizer.authorize_command(@tech_lead, bash(command), []),
               command

        assert use =~ "background" and use =~ "run_in_background: true"
      end

      # A Bash call whose run_in_background is false or missing runs in the foreground.
      call = put_in(bash("make start"), [:input, "run_in_background"], false)

      assert {:refused, :long_command_in_foreground, _use} =
               Authorizer.authorize_command(@tech_lead, call, [])
    end

    test "a listed command in the background, a command not on the list, or an Engineer's command runs" do
      for command <- ["make start", "mix test", "mix precommit"] do
        assert Authorizer.authorize_command(@tech_lead, background(command), []) == :ok
        assert Authorizer.authorize_command(@engineer, bash(command), []) == :ok
      end

      for command <- [
            "make",
            "make lint",
            "mix format",
            "git status",
            "echo mix test",
            "mix help test"
          ] do
        assert Authorizer.authorize_command(@tech_lead, bash(command), []) == :ok, command
      end

      assert Authorizer.authorize_command(@tech_lead, file("Read", "/e/mix test"), []) == :ok
    end

    test "an Owner's grant lets the TechLead run it in the foreground" do
      grants = [%{rule: "long_command_in_foreground", card: nil}]

      assert Authorizer.authorize_command(@tech_lead, bash("mix test"), grants) ==
               {:granted, :long_command_in_foreground}

      assert {:grant, %{rule: "long_command_in_foreground", count: 1}} =
               Authorizer.read_grant("the tech lead may run mix test in the foreground once")
    end
  end

  describe "deny_rules/1" do
    test "an Engineer gets the rules of every session, the TechLead also the long command rule; no other Role gets one" do
      ids = Enum.map(Authorizer.deny_rules(:engineer), & &1.id)

      assert ids == [
               :push_master,
               :remove_irreversible,
               :forge_owner_line,
               :type_into_tech_lead,
               :edit_policy_files
             ]

      assert Enum.map(Authorizer.deny_rules(:tech_lead), & &1.id) ==
               ids ++ [:long_command_in_foreground]

      assert Authorizer.deny_rules(:owner) == []
    end
  end

  describe "read_grant/1" do
    test "reads each form of the Owner's line" do
      assert Authorizer.read_grant("the tech lead may push the vault to master once") ==
               {:grant, %{account: "dendral-tech-lead", rule: "push_master", card: nil, count: 1}}

      assert Authorizer.read_grant(
               "The engineer of conductor#72 may remove Irreversible 3 times."
             ) ==
               {:grant,
                %{account: "card-conductor-72", rule: "remove_irreversible", card: nil, count: 3}}

      assert Authorizer.read_grant("remove Irreversible from conductor#84") ==
               {:grant,
                %{
                  account: "dendral-tech-lead",
                  rule: "remove_irreversible",
                  card: "conductor#84",
                  count: 1
                }}

      assert Authorizer.read_grant("withdraw the grants of the tech lead") ==
               {:withdraw, "dendral-tech-lead"}
    end

    test "a line with no count grants one use, and a line that names a Card grants for that Card" do
      assert {:grant, %{count: 1, card: nil}} =
               Authorizer.read_grant("the tech lead may push the vault to master")

      assert {:grant, %{rule: "remove_irreversible", card: "conductor#5", count: 2}} =
               Authorizer.read_grant(
                 "the tech lead may remove Irreversible from conductor#5 twice"
               )

      assert Authorizer.read_grant("the tech lead may push the vault to master 0 times") ==
               {:error, "a grant needs a count of 1 or more"}
    end

    test "a line of no form, of no Account or of no grantable rule grants nothing, and says why" do
      assert {:error, why} = Authorizer.read_grant("please look at conductor#72")
      assert why =~ "names no grant"

      assert {:error, why} = Authorizer.read_grant("the reviewer may push to master once")
      assert why =~ "names no Account"

      # conductor#173: no rule refuses an edit of AGENTS.md, so no grant names one.
      assert {:error, why} =
               Authorizer.read_grant("the engineer of conductor#72 may edit AGENTS.md once")

      assert why =~ "names no deny rule"

      assert {:error, why} = Authorizer.read_grant("the tech lead may type into the pane once")
      assert why =~ "names no deny rule"

      assert {:error, why} = Authorizer.read_grant("the tech lead may send to api/hooks/ once")
      assert why =~ "names no deny rule"
    end
  end
end
