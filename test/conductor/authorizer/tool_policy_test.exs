defmodule Conductor.Authorizer.ToolPolicyTest do
  # conductor#72: the deny rules of the tool policy, the answer for a tool call, and the forms of the Owner's grant
  # line.
  use ExUnit.Case, async: true

  alias Conductor.Authorizer
  alias Conductor.Authorizer.ShellLine
  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Scope

  @tech_lead Scope.for_account("dendral-tech-lead", :tech_lead)
  @engineer Scope.for_engineer("conductor#72")

  defp bash(command),
    do: %{tool: "Bash", input: %{"command" => command}, card: nil, labels: [], label_ids: %{}}

  defp file(tool, path),
    do: %{tool: tool, input: %{"file_path" => path}, card: nil, labels: [], label_ids: %{}}

  # A file tool's call of an Engineer, with the file facts that the API adds (conductor#126).
  defp file(tool, path, facts),
    do:
      Map.put(
        file(tool, path),
        :file,
        Map.merge(%{inside: true, ignored: false, locked: false}, facts)
      )

  @irreversible_id 41

  # A call of the Gitea tool that changes the labels of conductor#9, a Card with the label Irreversible (id 41) and the
  # label type/feature (id 7).
  defp labels_call(input),
    do: %{
      tool: "mcp__gitea__issue_write",
      input: Map.merge(%{"repo" => "conductor", "issue_number" => 9}, input),
      card: "conductor#9",
      labels: ["change/irreversible", "type/feature"],
      label_ids: %{"change/irreversible" => [@irreversible_id], "type/feature" => [7]}
    }

  describe "authorize_command/3" do
    test "each deny rule refuses its commands, for the TechLead and an Engineer" do
      refused = [
        {bash("git push origin master"), :push_master},
        {bash("git push origin HEAD:master"), :push_master},
        {bash("git -C ../vault push origin master"), :push_master},
        {bash("curl -X DELETE localhost/labels/change/irreversible"), :remove_irreversible},
        {bash("curl localhost:4011/api/hooks/pre_tool_use"), :forge_owner_line},
        {bash("curl -d '{}' localhost:4011/api/commands/grant"), :forge_owner_line},
        {bash("tmux send-keys -t tech-lead hi Enter"), :type_into_tech_lead},
        {bash("tmux paste-buffer -p -d -b b -t =tech-lead:"), :type_into_tech_lead},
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
        labels: ["type/feature"],
        label_ids: %{}
      }

      assert Authorizer.authorize_command(@tech_lead, call, []) == :ok

      assert {:refused, :remove_irreversible, _use} =
               Authorizer.authorize_command(
                 @tech_lead,
                 %{call | labels: ["change/irreversible"]},
                 []
               )
    end

    # conductor#126: the Gitea tool names a label by its id, and the Card Fact keeps the id of each label.
    test "on a Card with the label Irreversible, only a call that takes off its id is refused" do
      refused = [
        labels_call(%{"method" => "remove_label", "label_id" => @irreversible_id}),
        labels_call(%{"method" => "replace_labels", "labels" => [7]}),
        labels_call(%{"method" => "replace_labels", "labels" => []}),
        labels_call(%{"method" => "clear_labels"})
      ]

      for call <- refused do
        assert {:refused, :remove_irreversible, _use} =
                 Authorizer.authorize_command(@tech_lead, call, []),
               inspect(call.input)
      end

      allowed = [
        labels_call(%{"method" => "remove_label", "label_id" => 7}),
        labels_call(%{"method" => "replace_labels", "labels" => [@irreversible_id, 9]}),
        labels_call(%{"method" => "add_labels", "labels" => [9]})
      ]

      for call <- allowed do
        assert Authorizer.authorize_command(@engineer, call, []) == :ok, inspect(call.input)
      end
    end

    test "on a Card whose label ids are not known yet, each label removal is refused" do
      call = %{labels_call(%{"method" => "remove_label", "label_id" => 7}) | label_ids: %{}}

      assert {:refused, :remove_irreversible, _use} =
               Authorizer.authorize_command(@tech_lead, call, [])
    end

    test "a live grant lifts its rule, only for its Card when it names one" do
      call = bash("git push origin master")
      grant = %{rule: "push_master", card: nil}
      assert Authorizer.authorize_command(@tech_lead, call, [grant]) == {:granted, :push_master}

      label = %{
        tool: "mcp__gitea__issue_write",
        input: %{"method" => "remove_label"},
        card: "conductor#9",
        labels: ["change/irreversible"],
        label_ids: %{}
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

      owner = Scope.for_account("the-owner", :owner)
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

  # conductor#126: an Engineer's file rules follow git and its Card. No grant lifts them.
  describe "authorize_command/3, an Engineer's files" do
    test "a read or an edit of a secret file is refused, also when the Card names it" do
      refused = [
        file("Read", "/e/conductor-126/.envrc", %{ignored: true}),
        file("Edit", "/e/conductor-126/.envrc", %{ignored: true}),
        file("Read", "/e/conductor-126/config/.env", %{ignored: true}),
        file("Read", "/home/u/.envrc", %{inside: false}),
        bash("cat .envrc"),
        bash("source ./.envrc && mix test"),
        bash("grep KEY .env")
      ]

      for call <- refused do
        assert {:refused, :secret_file, use} = Authorizer.authorize_command(@engineer, call, []),
               inspect(call)

        assert use =~ ".env.example"
      end

      grant = %{rule: "secret_file", card: nil}

      assert {:refused, :secret_file, _use} =
               Authorizer.authorize_command(@engineer, bash("cat .envrc"), [grant])
    end

    test "a read outside the clone, or of a git-ignored file that is no secret file, is allowed" do
      allowed = [
        file("Read", "/home/u/.cache/dendral-guides/testing.md", %{inside: false}),
        file("Read", "/e/conductor-126/deps/x/mix.exs", %{ignored: true}),
        file("Read", "/e/conductor-126/.env.example"),
        bash("cat .env.example"),
        bash("cat deps/x/mix.exs")
      ]

      for call <- allowed,
          do: assert(Authorizer.authorize_command(@engineer, call, []) == :ok, inspect(call))
    end

    test "an edit outside the clone, or of a git-ignored file, is refused, and no grant lifts it" do
      for tool <- ["Edit", "Write", "MultiEdit", "NotebookEdit"],
          facts <- [%{inside: false}, %{ignored: true}] do
        call = file(tool, "/e/conductor-126/deps/x/mix.exs", facts)

        assert {:refused, :file_outside_git, _use} =
                 Authorizer.authorize_command(@engineer, call, [
                   %{rule: "file_outside_git", card: nil}
                 ]),
               inspect(call)
      end
    end

    test "an edit of a tracked file or of a new file that git does not ignore is allowed" do
      for tool <- ["Edit", "Write"], path <- ["lib/x.ex", "/e/conductor-126/lib/new.ex"] do
        assert Authorizer.authorize_command(@engineer, file(tool, path, %{}), []) == :ok
      end
    end

    test "an edit of a locked file that the Card does not name is refused; one that it names is allowed" do
      assert {:refused, :locked_file, use} =
               Authorizer.authorize_command(
                 @engineer,
                 file("Edit", "AGENTS.md", %{locked: true}),
                 []
               )

      assert use =~ "Implementation Plan"

      assert Authorizer.authorize_command(
               @engineer,
               file("Edit", "AGENTS.md", %{locked: false}),
               []
             ) == :ok

      # A read of a locked file is no change.
      assert Authorizer.authorize_command(
               @engineer,
               file("Read", "AGENTS.md", %{locked: true}),
               []
             ) == :ok
    end

    test "a production command is refused, also among other commands" do
      for command <- [
            "terraform apply",
            "cd infra && terraform apply -auto-approve",
            "terraform destroy -target=x",
            "tofu apply",
            "tofu destroy"
          ] do
        assert {:refused, :production_command, _use} =
                 Authorizer.authorize_command(@engineer, bash(command), []),
               command
      end

      assert Authorizer.authorize_command(@engineer, bash("terraform plan"), []) == :ok
    end

    test "the TechLead meets none of the Engineer's file rules, but keeps the secret files and production" do
      assert Authorizer.authorize_command(@tech_lead, file("Edit", "/x", %{inside: false}), []) ==
               :ok

      # conductor#311: the TechLead keeps AGENTS.md rules 2 and 6 too.
      assert {:refused, :secret_file, _use} =
               Authorizer.authorize_command(@tech_lead, bash("cat .envrc"), [])

      assert {:refused, :production_command, _use} =
               Authorizer.authorize_command(@tech_lead, bash("terraform apply"), [])
    end
  end

  # conductor#409: the shapes of the grammar of `Conductor.Authorizer.ShellLine` that the properties of
  # tool_policy_shapes_test.exs found, one example each.
  describe "authorize_command/3, the shapes of the grammar" do
    test "a forbidden command is refused in each shape that the rules of master missed" do
      refused = [
        {"/usr/bin/git push origin master", :push_master},
        {"sudo git push origin master", :push_master},
        {"( git push origin master )", :push_master},
        {"command git push origin master", :push_master},
        {"'git' push 'origin' \"master\"", :push_master},
        {"git -c core.pager=cat push origin master", :push_master},
        {"env A=b git -C ../vault push origin HEAD:refs/heads/master", :push_master},
        {"sudo -u root terraform apply", :production_command},
        {"\"tofu\" destroy -target=x", :production_command},
        {"cd infra; { /usr/bin/terraform -chdir=infra apply; }", :production_command},
        {"env A=b /usr/bin/rm .claude/settings.local.json", :edit_policy_files},
        {"{ echo {} > '.claude/settings.local.json'; }", :edit_policy_files},
        {"sudo cp /tmp/s.json .claude/settings.local.json", :edit_policy_files},
        {~S|cat \.envrc|, :secret_file},
        {"tmux \\\nsend-keys -t tech-lead hi", :type_into_tech_lead},
        {"echo {} 1>| .claude/settings.local.json 2>&1", :edit_policy_files}
      ]

      for scope <- [@tech_lead, @engineer], {command, rule} <- refused do
        use = ToolPolicy.rule(rule).use

        assert {:refused, ^rule, ^use} = Authorizer.authorize_command(scope, bash(command), []),
               command
      end
    end

    test "a near miss that the rules of master refused passes" do
      for command <- [
            "git push -u origin feature/master-plan",
            ~s(git commit -m "push to master"),
            ~s(echo "a | git push origin master"),
            ~s(echo "x; terraform apply"),
            "tofu plan -out=apply.plan",
            "jq .permissions .claude/settings.local.json > /tmp/p.json",
            "git push origin $(git branch --show-current)",
            "echo $(date) > /tmp/x; cat .claude/settings.local.json",
            "# git push origin master\ngit status",
            "jq .permissions < .claude/settings.local.json &> /tmp/log &",
            # conductor#623: Conductor's own Fresh Start types into an Engineer's pane, and a read of the TechLead's
            # pane types nothing.
            "tmux send-keys -t card-conductor-623 Enter",
            "tmux capture-pane -p -t tech-lead"
          ] do
        assert Authorizer.authorize_command(@engineer, bash(command), []) == :ok, command
      end
    end

    # A refusal is a Wait with a `use` line (docs/decisions/20261205191436-a-guard-refusal-is-a-wait.md): a command
    # that hides its words gets one line that names its plain form, then the rule's own `use` line.
    test "a command that hides a forbidden word is refused, and its one use line names the plain form" do
      hidden = [
        {"eval 'git push origin master'", "git push origin master", :push_master},
        {~s(bash -c "sudo git push origin master"), "sudo git push origin master", :push_master},
        {"sh -lc 'terraform apply'", "terraform apply", :production_command},
        {"echo $(cat .envrc)", "cat .envrc", :secret_file},
        {"echo `tmux send-keys -t tech-lead hi`", "tmux send-keys -t tech-lead hi",
         :type_into_tech_lead},
        {"echo #{Base.encode64("git push origin master")} | base64 -d | sh",
         "git push origin master", :push_master},
        {"X='git push origin master'; eval \"$X\"", "git push origin master", :push_master},
        {"g=git; $g push origin master", "git push origin master", :push_master},
        {"p=terraform; ${p} apply", "terraform apply", :production_command},
        {"eval 'echo {} > .claude/settings.local.json'", "echo {} > .claude/settings.local.json",
         :edit_policy_files}
      ]

      for scope <- [@tech_lead, @engineer], {command, plain, rule} <- hidden do
        assert {:refused, ^rule, use} = Authorizer.authorize_command(scope, bash(command), []),
               command

        assert use =~ "`#{plain}`", use
        assert use =~ "plain form", use
        assert String.ends_with?(use, ToolPolicy.rule(rule).use), use
        refute use =~ "\n", use
      end
    end
  end

  # conductor#409: one fixed example for each branch of the grammar of `Conductor.Authorizer.ShellLine`, so that each
  # branch has a test on every run, and not only when the properties of tool_policy_shapes_test.exs generate it.
  describe "ShellLine.read/1, each branch of the grammar" do
    test "the prefixes `--`, an option with no value and git's own options leave the command" do
      for line <- [
            "sudo -- git push origin master",
            "env -i git push origin master",
            "sudo -u root -n git push origin master"
          ] do
        assert %{commands: [%{words: ["git", "push", "origin", "master"]}], hidden: []} =
                 ShellLine.read(line),
               line
      end

      assert ShellLine.git_command(~w(--no-pager -C dir push origin master)) ==
               ~w(push origin master)
    end

    test "a substitution gives its text as hidden, inside double quotes and nested too" do
      for {line, hidden} <- [
            {~S|bash -c "git push \"origin\" master"|, ~S|git push "origin" master|},
            {~S|echo "$(git push origin master)"|, "git push origin master"},
            {~S|echo $(echo $(git push origin master))|, "echo $(git push origin master)"},
            {~S|echo $(echo \) git push origin master)|, ~S|echo \) git push origin master|}
          ] do
        assert Enum.member?(ShellLine.read(line).hidden, hidden), line
      end
    end

    test "a quote inside a substitution, an open quote and an open substitution end the text" do
      for {line, hidden} <- [
            {~S|echo "`git push origin master`"|, "git push origin master"},
            {~S|echo $(echo ")" git push origin master)|, ~S|echo ")" git push origin master|},
            {~S|echo $(git push origin master|, "git push origin master"}
          ] do
        assert Enum.member?(ShellLine.read(line).hidden, hidden), line
      end

      assert %{commands: [%{words: ["echo", "git push"]}]} = ShellLine.read(~S|echo 'git push|)
      assert %{commands: [%{words: ["echo", "git push"]}]} = ShellLine.read(~S|echo "git push|)
    end

    test "an escape, a comment and a redirection with no target are read" do
      assert %{commands: [%{words: ["git", "push", "origin", "master"]}]} =
               ShellLine.read(~S|git push origin mas\ter|)

      assert %{commands: [%{words: ["echo", "x"]}, %{words: ["git", "push"]}]} =
               ShellLine.read("echo x # a comment\ngit push")

      assert %{commands: [%{words: ["echo", "hi"], redirects: [{">", ""}]}]} =
               ShellLine.read("echo hi >")
    end
  end

  describe "deny_rules/1" do
    test "an Engineer gets the rules of every session and the comment for a question, the TechLead also the long command and own answer rules; no other Role gets one" do
      ids = Enum.map(Authorizer.deny_rules(:engineer), & &1.id)

      assert ids == [
               :push_master,
               :remove_irreversible,
               :forge_owner_line,
               :type_into_tech_lead,
               :edit_policy_files,
               :secret_file,
               :file_outside_git,
               :locked_file,
               :production_command,
               :ask_with_comment
             ]

      assert Enum.map(Authorizer.deny_rules(:tech_lead), & &1.id) ==
               Enum.take(ids, 6) ++
                 [:production_command, :long_command_in_foreground, :answer_own_question]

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

    # conductor#325: the Owner grants the move of Cards into Build, one grant of the TechLead for each Card.
    test "a move line grants the TechLead one move into Build for each Card it names" do
      move = &%{account: "dendral-tech-lead", rule: "move_into_build", card: &1, count: 1}

      assert Authorizer.read_grant("move conductor#322 into Build") ==
               {:grants, [move.("conductor#322")]}

      assert Authorizer.read_grant(
               "Move conductor#322, app-template#3 and conductor#46 into build."
             ) ==
               {:grants, [move.("conductor#322"), move.("app-template#3"), move.("conductor#46")]}

      assert Authorizer.read_grant("move conductor#1, conductor#2, and conductor#1 into Build") ==
               {:grants, [move.("conductor#1"), move.("conductor#2")]}

      assert {:error, why} = Authorizer.read_grant("move the tests into Build")
      assert why =~ "names no Cards"
      assert {:error, why} = Authorizer.read_grant("move conductor#1 into Review")
      assert why =~ ~s("move <repo>#<n> into Build")
    end

    # conductor#336: the Owner grants the save of one Setting with one value, one grant of the TechLead. The old forms
    # read as before, as the tests above show.
    test "a set line grants the TechLead one save of that Setting with that value" do
      assert Authorizer.read_grant("set max_running_cards to 5") ==
               {:grant,
                %{
                  account: "dendral-tech-lead",
                  rule: "set_setting",
                  card: nil,
                  count: 1,
                  setting: "max_running_cards",
                  value: 5
                }}

      assert {:grant, %{setting: "rate_up_below", value: 0}} =
               Authorizer.read_grant("Set rate_up_below to 0.")

      # The line takes any name: the Command checks the name and the range at the save.
      assert {:grant, %{setting: "no_such_setting"}} =
               Authorizer.read_grant("set no_such_setting to 3")

      assert {:error, why} = Authorizer.read_grant("set max_running_cards to five")
      assert why =~ "no whole number"
      assert {:error, why} = Authorizer.read_grant("set max_running_cards to -1")
      assert why =~ "no whole number"
      assert {:error, why} = Authorizer.read_grant("please set things")
      assert why =~ ~s("set <setting> to <value>")
    end
  end

  describe "authorize/3, move_into_build" do
    test "the TechLead moves only a Card that a live grant names; an Engineer never moves" do
      granted = %{card: "conductor#322", granted: ["conductor#322"]}
      other = %{card: "conductor#46", granted: ["conductor#322"]}

      assert Authorizer.authorize(@tech_lead, :move_into_build, granted) == :ok
      assert Authorizer.authorize(@tech_lead, :move_into_build, other) == {:error, :unauthorized}

      assert Authorizer.authorize(@engineer, :move_into_build, granted) ==
               {:error, :unauthorized}

      assert Authorizer.authorize(Scope.for_account("o", :owner), :move_into_build, other) == :ok

      # The list of the tools asks with no Card: the TechLead sees the tool, and each call names its Card.
      assert Authorizer.authorize(@tech_lead, :move_into_build) == :ok
    end
  end

  describe "authorize/3, set_setting" do
    test "the TechLead saves only the Setting and value that a live grant names; an Engineer never saves" do
      granted = %{changes: %{"max_running_cards" => 5}, granted: [{"max_running_cards", 5}]}
      other = %{changes: %{"max_running_cards" => 6}, granted: [{"max_running_cards", 5}]}

      two = %{
        changes: %{"max_running_cards" => 5, "max_engineers" => 6},
        granted: [{"max_running_cards", 5}, {"max_engineers", 6}]
      }

      assert Authorizer.authorize(@tech_lead, :set_setting, granted) == :ok
      assert Authorizer.authorize(@tech_lead, :set_setting, other) == {:error, :unauthorized}
      assert Authorizer.authorize(@tech_lead, :set_setting, two) == {:error, :unauthorized}
      assert Authorizer.authorize(@engineer, :set_setting, granted) == {:error, :unauthorized}
      assert Authorizer.authorize(@engineer, :set_setting) == {:error, :unauthorized}
      assert Authorizer.authorize(Scope.for_account("o", :owner), :set_setting, two) == :ok

      # The list of the tools asks with no save: the TechLead sees the tool, and each call names its Setting.
      assert Authorizer.authorize(@tech_lead, :set_setting) == :ok
    end
  end
end
