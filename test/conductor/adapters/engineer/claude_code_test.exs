defmodule Conductor.Adapters.Engineer.ClaudeCodeTest do
  @moduledoc """
  The Claude Code module of the Engineer Adapter builds its commands in Elixir and runs them
  (lib/conductor/adapters/engineer/claude_code.ex). The clone runs the real `git` on a repo in a temporary folder. CI
  has no `tmux`, so a stand-in script (test/fixtures/shell/tmux) records each `tmux` call. The settings file of Claude
  Code is a file in the temporary folder.
  """

  # Not async: the test changes the module's config, and puts the stand-in tmux first on the PATH of the whole VM.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Engineer.ClaudeCode
  alias Conductor.HookRunner
  alias Conductor.Prompts

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    path = System.get_env("PATH")
    origin = Path.join(tmp, "origin")
    {_out, 0} = System.cmd("git", ["init", "--quiet", Path.join(origin, "conductor.git")])

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config,
        folder: Path.join(tmp, "engineers"),
        repo_base: origin,
        claude_settings: Path.join(tmp, "claude.json"),
        keys_pause: 0
      )
    )

    System.put_env("PATH", Path.expand("test/fixtures/shell") <> ":" <> path)
    System.put_env("FAKE_TMUX_LOG", Path.join(tmp, "tmux.log"))
    System.put_env("FAKE_TMUX_SESSIONS", Path.join(tmp, "sessions"))

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, config)
      System.put_env("PATH", path)
      System.delete_env("FAKE_TMUX_LOG")
      System.delete_env("FAKE_TMUX_SESSIONS")
    end)

    {:ok,
     %{
       dir: Path.join([tmp, "engineers", "conductor-7"]),
       origin: origin,
       folder: Path.join(tmp, "engineers"),
       settings: Path.join(tmp, "claude.json")
     }}
  end

  test "the start clones the Card's repo, then starts claude in a session named for the Card", %{
    dir: dir,
    origin: origin,
    tmp_dir: tmp
  } do
    assert ClaudeCode.start("conductor#7", prompt()) == :ok

    assert {"#{origin}/conductor.git\n", 0} ==
             System.cmd("git", ["-C", dir, "remote", "get-url", "origin"])

    assert [session] = String.split(File.read!(Path.join(tmp, "tmux.log")), "\n", trim: true)

    assert session =~ "new-session -d -s card-conductor-7 -c #{dir} "

    assert session =~
             " claude --name card-conductor-7 --remote-control card-conductor-7 "

    assert session =~ "conductor#7."
  end

  test "the session runs claude in the session wrapper, with the report's Card, token, log and API (conductor#117)",
       %{dir: dir, folder: folder, tmp_dir: tmp} do
    assert ClaudeCode.start("conductor#7", prompt()) == :ok
    [session] = String.split(File.read!(Path.join(tmp, "tmux.log")), "\n", trim: true)
    report = Path.join([folder, ".hooks", "session_end.exs"])

    token =
      Path.join(Application.fetch_env!(:conductor, Conductor.Tokens)[:folder], "conductor-7")

    assert session =~ "-c #{dir} #{System.find_executable("sh")} -c trap : HUP INT TERM QUIT; "

    assert session =~
             " sh #{System.find_executable("elixir")} #{report} conductor#7 #{token} #{dir}.log 2.0 " <>
               "http://127.0.0.1:9 claude --name card-conductor-7 "

    assert File.read!(report) ==
             File.read!(
               Application.app_dir(:conductor, "priv/adapters/claude_code/session_end.exs")
             )
  end

  test "each start writes a new Engineer token of the Card that only Conductor's Linux user reads (conductor#97)" do
    assert ClaudeCode.start("conductor#7", prompt()) == :ok

    file = Path.join(Application.fetch_env!(:conductor, Conductor.Tokens)[:folder], "conductor-7")
    assert Conductor.Tokens.verify(File.read!(file)) == {:ok, {:engineer, "conductor#7"}}
    assert File.stat!(file).mode |> Bitwise.band(0o777) == 0o600
    assert File.stat!(Path.dirname(file)).mode |> Bitwise.band(0o777) == 0o700
  end

  # The repo base names a Git host, an identity: it comes from ENGINEER_REPO_BASE only (conductor#115).
  test "the default clone folder comes from config/config.exs, and the repo base has no default" do
    config = Config.Reader.read!("config/config.exs", env: :prod)[:conductor][ClaudeCode]
    assert config[:folder] == "/var/lib/conductor/engineers"
    assert config[:repo_base] == nil
    assert config[:claude_settings] == "~/.claude.json"
  end

  test "starts the Engineer once: the clone and the session, then running?/1 finds the session",
       %{dir: dir, tmp_dir: tmp} do
    refute ClaudeCode.running?("conductor#7")
    assert ClaudeCode.start("conductor#7", prompt()) == :ok
    assert File.dir?(Path.join(dir, ".git"))
    assert ClaudeCode.running?("conductor#7")
    refute ClaudeCode.running?("conductor#77")

    log = File.read!(Path.join(tmp, "tmux.log"))

    assert log =~ "new-session -d -s card-conductor-7 -c #{dir} "

    assert log =~
             " claude --name card-conductor-7 " <>
               "--remote-control card-conductor-7 --settings #{dir}.settings.json " <>
               "You are the Engineer of Card conductor#7."

    assert log =~ "has-session -t =card-conductor-77"
  end

  test "a folder that holds a clone stays as it is: the start only starts the session", %{
    dir: dir,
    tmp_dir: tmp
  } do
    assert ClaudeCode.start("conductor#7", prompt()) == :ok
    File.write!(Path.join(dir, "work.txt"), "unpushed work")
    # The session ends, so the stand-in tmux starts it again.
    File.write!(Path.join(tmp, "sessions"), "")
    File.rm!(Path.join(tmp, "tmux.log"))

    assert ClaudeCode.start("conductor#7", prompt()) == :ok
    assert File.read!(Path.join(tmp, "tmux.log")) =~ ~r/\Anew-session -d -s card-conductor-7 /
    assert File.read!(Path.join(dir, "work.txt")) == "unpushed work"
  end

  test "a command that fails stops the start, and the error names its program and output", %{
    tmp_dir: tmp
  } do
    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(Application.fetch_env!(:conductor, ClaudeCode),
        folder: Path.join(tmp, "engineers"),
        repo_base: Path.join(tmp, "none")
      )
    )

    assert {:error, {:git, 128, out}} = ClaudeCode.start("conductor#7", prompt())
    assert out =~ "none"
    refute File.exists?(Path.join(tmp, "tmux.log"))
  end

  test "the start trusts the Card's clone in the settings file and keeps every other key", %{
    settings: settings,
    dir: dir
  } do
    other = %{
      "projects" => %{dir => %{"allowedTools" => ["Bash"]}, "/home/a" => %{"x" => 1}},
      "mcpServers" => %{"gitea" => %{"type" => "http"}},
      "theme" => "dark"
    }

    File.write!(settings, Jason.encode!(other))
    File.chmod!(settings, 0o640)

    assert ClaudeCode.start("conductor#7", prompt()) == :ok

    assert Jason.decode!(File.read!(settings)) == %{
             "projects" => %{
               dir => %{"allowedTools" => ["Bash"], "hasTrustDialogAccepted" => true},
               "/home/a" => %{"x" => 1}
             },
             "mcpServers" => %{"gitea" => %{"type" => "http"}},
             "theme" => "dark",
             "hasSeenAutoModeOutsideReadPrompt" => true,
             "autoModeEnvSetup" => %{"dismissed" => true}
           }

    assert Bitwise.band(File.stat!(settings).mode, 0o777) == 0o640
  end

  test "with no settings file, the start writes one with only the three values, with mode 600", %{
    settings: settings,
    dir: dir
  } do
    assert ClaudeCode.start("conductor#7", prompt()) == :ok

    assert Jason.decode!(File.read!(settings)) == %{
             "projects" => %{dir => %{"hasTrustDialogAccepted" => true}},
             "hasSeenAutoModeOutsideReadPrompt" => true,
             "autoModeEnvSetup" => %{"dismissed" => true}
           }

    assert Bitwise.band(File.stat!(settings).mode, 0o777) == 0o600
  end

  test "the start declines the offer \"Teach auto mode about your environment?\" and keeps its count (conductor#96)",
       %{settings: settings, dir: dir} do
    File.write!(settings, Jason.encode!(%{"autoModeEnvSetup" => %{"denials" => 5}}))

    assert ClaudeCode.start("conductor#7", prompt()) == :ok

    assert Jason.decode!(File.read!(settings))["autoModeEnvSetup"] == %{
             "denials" => 5,
             "dismissed" => true
           }

    assert run_claude(dir, settings) =~ "Working on:"
  end

  test "a settings file that already declines the offer is not written again (conductor#96)", %{
    settings: settings,
    dir: dir
  } do
    text = """
    {"projects": {"#{dir}": {"hasTrustDialogAccepted": true}}, "hasSeenAutoModeOutsideReadPrompt": true,
     "autoModeEnvSetup": {"denials": 5, "dismissed": true}}
    """

    File.write!(settings, text)

    assert ClaudeCode.start("conductor#7", prompt()) == :ok
    assert File.read!(settings) == text
  end

  for {name, text} <- [
        {"a JSON list", "[1, 2]"},
        {"not JSON", "{oops"},
        {"a projects that is not an object", ~s({"projects": []})},
        {"an autoModeEnvSetup that is not an object", ~s({"autoModeEnvSetup": 5})}
      ] do
    test "a settings file that holds #{name} starts no session, and the error names the file", %{
      settings: settings,
      tmp_dir: tmp
    } do
      File.write!(settings, unquote(text))

      assert {:error, {:claude_settings, ^settings, _reason}} =
               ClaudeCode.start("conductor#7", prompt())

      assert File.read!(settings) == unquote(text)
      refute File.exists?(Path.join(tmp, "tmux.log"))
      refute File.exists?(Path.join([tmp, "engineers", "conductor-7"]))
    end
  end

  test "a settings file that cannot be written starts no session, and the error names the file",
       %{
         settings: settings,
         tmp_dir: tmp
       } do
    # A folder at the path of the temporary file stops the write, even for root.
    File.mkdir_p!(settings <> ".conductor")

    assert {:error, {:claude_settings, ^settings, :eisdir}} =
             ClaudeCode.start("conductor#7", prompt())

    refute File.exists?(settings)
    refute File.exists?(Path.join(tmp, "tmux.log"))
  end

  test "a folder of the Engineers that cannot be made starts no session, and the error names it",
       %{folder: folder, tmp_dir: tmp} do
    # A file at the path of the folder stops the hooks file of conductor#53.
    File.write!(folder, "")

    assert {:error, {:claude_settings, ^folder, :enotdir}} =
             ClaudeCode.start("conductor#7", prompt())

    refute File.exists?(Path.join(tmp, "tmux.log"))
  end

  describe "the Fresh Start (conductor#33)" do
    test "types Escape, /clear and the first prompt into the Card's session, each Enter as its own key",
         %{
           tmp_dir: tmp
         } do
      prompt = prompt()
      assert ClaudeCode.fresh_start("conductor#7", prompt()) == :ok

      assert File.read!(Path.join(tmp, "tmux.log")) ==
               """
               send-keys -t =card-conductor-7: Escape
               send-keys -t =card-conductor-7: -l /clear
               send-keys -t =card-conductor-7: Enter
               send-keys -t =card-conductor-7: -l #{prompt}
               send-keys -t =card-conductor-7: Enter
               """
    end

    test "the start and the Fresh Start give the same first prompt", %{tmp_dir: tmp} do
      prompt = prompt()
      log = Path.join(tmp, "tmux.log")

      assert ClaudeCode.start("conductor#7", prompt()) == :ok
      assert String.ends_with?(File.read!(log), " " <> prompt <> "\n")

      File.rm!(log)
      assert ClaudeCode.fresh_start("conductor#7", prompt()) == :ok
      assert File.read!(log) =~ "-l " <> prompt <> "\n"
    end

    test "the first prompt names the Card's branch and pull request as the place of earlier work",
         %{
           tmp_dir: tmp
         } do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok
      log = File.read!(Path.join(tmp, "tmux.log"))

      assert log =~
               "A branch */7-* and a pull request whose body says `Closes #7` may hold earlier work"

      assert log =~
               "Judge that work against the Card: keep what serves the Card, and change what does not."
    end

    test "runs the keys in order on the session", %{tmp_dir: tmp} do
      assert ClaudeCode.fresh_start("conductor#7", prompt()) == :ok

      keys =
        tmp
        |> Path.join("tmux.log")
        |> File.read!()
        |> String.split("\n", trim: true)

      assert [
               "send-keys -t =card-conductor-7: Escape",
               "send-keys -t =card-conductor-7: -l /clear" | _
             ] = keys

      assert length(keys) == 5
    end

    test "the default pause between two keys is half a second" do
      config = Config.Reader.read!("config/config.exs", env: :prod)[:conductor][ClaudeCode]
      assert config[:keys_pause] == 500
    end
  end

  describe "the prompt of a red CI (conductor#66) and the notice of an Input (conductor#57)" do
    test "types the text it gets, then Enter, with no Escape and no /clear",
         %{
           tmp_dir: tmp
         } do
      prompt =
        Prompts.fill("engineer/ci_red", card: "conductor#7", number: "7", commit: "c0ffee1")

      assert ClaudeCode.tell("conductor#7", prompt) == :ok

      assert File.read!(Path.join(tmp, "tmux.log")) ==
               """
               send-keys -t =card-conductor-7: -l #{prompt}
               send-keys -t =card-conductor-7: Enter
               """
    end

    test "the prompt names the commit and the Card, and says to skip it after a newer push" do
      prompt =
        Prompts.fill("engineer/ci_red", card: "conductor#7", number: "7", commit: "c0ffee1")

      assert prompt =~ "commit c0ffee1"
      assert prompt =~ "conductor#7, whose body says `Closes #7`"
      assert prompt =~ "If you pushed a newer commit after c0ffee1, skip this prompt."
    end
  end

  describe "between turns (conductor#57)" do
    test "the Engineer is between turns when the last hook that wrote its state line is Stop", %{
      folder: folder
    } do
      state = Path.join(folder, "conductor-7.state")
      File.mkdir_p!(folder)

      refute ClaudeCode.between_turns?("conductor#7")

      for {hook, between?} <- [
            {"UserPromptSubmit", false},
            {"PostToolUse", false},
            {"Notification", false},
            {"Stop", true},
            {"SessionEnd", false}
          ] do
        File.write!(state, ~s({"at":1764950000,"hook":"#{hook}","input":{}}\n))
        assert ClaudeCode.between_turns?("conductor#7") == between?, hook
      end

      idle =
        ~s({"at":1764950060,"hook":"Notification","input":{"notification_type":"idle_prompt"}}\n)

      File.write!(state, idle)
      assert ClaudeCode.between_turns?("conductor#7")

      File.write!(state, "not a line")
      refute ClaudeCode.between_turns?("conductor#7")
    end

    test "an Engineer that sits idle after Stop stays between turns until its next prompt", %{
      dir: dir
    } do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok
      hooks = Jason.decode!(File.read!(dir <> ".settings.json"))["hooks"]

      HookRunner.run(hooks, "Stop", %{"hook_event_name" => "Stop"})
      assert ClaudeCode.between_turns?("conductor#7")

      # Claude Code fires this hook when its prompt has waited 60 seconds after the turn.
      HookRunner.run(hooks, "Notification", %{
        "hook_event_name" => "Notification",
        "notification_type" => "idle_prompt",
        "message" => "Claude is waiting for your input"
      })

      assert %{"hook" => "Stop"} = Jason.decode!(File.read!(dir <> ".state"))
      assert ClaudeCode.between_turns?("conductor#7")

      HookRunner.run(hooks, "UserPromptSubmit", %{"hook_event_name" => "UserPromptSubmit"})
      refute ClaudeCode.between_turns?("conductor#7")

      HookRunner.run(hooks, "Notification", %{
        "hook_event_name" => "Notification",
        "notification_type" => "permission_prompt",
        "message" => "Claude needs your permission to use Bash"
      })

      refute ClaudeCode.between_turns?("conductor#7")
    end
  end

  describe "the settings of the tool policy (conductor#72)" do
    test "the start writes the Engineer's deny rules and hook into its clone, and git ignores the file",
         %{
           tmp_dir: tmp
         } do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok
      clone = Path.join(tmp, "engineers/conductor-7")

      settings =
        clone |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()

      assert "Bash(git push *master*)" in settings["permissions"]["deny"]
      assert [%{"matcher" => "*", "hooks" => [hook]}] = settings["hooks"]["PreToolUse"]
      assert hook["command"] =~ "api_hook.sh' 'pre_tool_use'"
      assert hook["command"] =~ "conductor-7'"
      refute Map.has_key?(settings["hooks"], "UserPromptSubmit")

      # Each refusal of Claude Code's auto mode classifier goes to the API too (conductor#222).
      assert [%{"matcher" => "*", "hooks" => [denied]}] = settings["hooks"]["PermissionDenied"]
      assert denied["command"] =~ "api_hook.sh' 'permission_denied'"
      assert File.read!(Path.join(clone, ".git/info/exclude")) =~ ".claude/settings.local.json"

      # Each session start has the API write the settings with the live grants and the Card's locked files
      # (conductor#126).
      assert [%{"matcher" => "*", "hooks" => [started]}] = settings["hooks"]["SessionStart"]
      assert started["command"] =~ "api_hook.sh' 'session_start'"
    end

    test "an Engineer's settings deny each edit of the locked files they get, by name in any folder (conductor#126)",
         %{tmp_dir: tmp} do
      assert ClaudeCode.write_settings("card-conductor-8", [], ["AGENTS.md", "PHOENIX.md"]) == :ok

      deny =
        tmp
        |> Path.join("engineers/conductor-8/.claude/settings.local.json")
        |> File.read!()
        |> Jason.decode!()
        |> get_in(["permissions", "deny"])

      for tool <- ["Edit", "Write", "MultiEdit"], file <- ["AGENTS.md", "PHOENIX.md"] do
        assert "#{tool}(**/#{file})" in deny
      end

      refute Enum.any?(deny, &(&1 =~ "engineering-guidelines.md"))
      # The secret files and the production commands are denied whatever the Card names.
      assert "Read(**/.envrc)" in deny
      assert "Bash(*terraform apply*)" in deny
    end

    test "an Engineer's file facts come from its clone (conductor#126)", %{tmp_dir: tmp} do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok
      clone = Path.join(tmp, "engineers/conductor-7")

      assert ClaudeCode.file_facts("conductor#7", "lib/x.ex") ==
               %{inside: true, ignored: false, relative: "lib/x.ex"}

      assert %{inside: false} = ClaudeCode.file_facts("conductor#7", Path.join(tmp, "x.ex"))
      assert %{inside: true} = ClaudeCode.file_facts("conductor#7", Path.join(clone, "README.md"))
    end

    test "an Engineer's settings turn prompt suggestions off, and the TechLead's leave them as they are (conductor#223)",
         %{tmp_dir: tmp} do
      assert ClaudeCode.write_settings("card-conductor-8", [], []) == :ok
      assert ClaudeCode.write_settings("dendral-tech-lead", [], []) == :ok

      read = fn name ->
        tmp
        |> Path.join("engineers/#{name}/.claude/settings.local.json")
        |> File.read!()
        |> Jason.decode!()
      end

      assert read.("conductor-8")["promptSuggestionEnabled"] == false
      refute Map.has_key?(read.("tech-lead"), "promptSuggestionEnabled")
    end

    test "a clone with no exclude file gets one, and a second write adds no second line", %{
      tmp_dir: tmp
    } do
      clone = Path.join(tmp, "engineers/conductor-8")
      File.mkdir_p!(Path.join(clone, ".git"))

      assert ClaudeCode.write_settings("card-conductor-8", [], []) == :ok
      assert ClaudeCode.write_settings("card-conductor-8", ["push_master"], []) == :ok

      exclude = File.read!(Path.join(clone, ".git/info/exclude"))
      assert length(String.split(exclude, ".claude/settings.local.json")) == 2
    end

    test "a write keeps the file's other values, and leaves out each lifted rule", %{tmp_dir: tmp} do
      dir = Path.join(tmp, "engineers/tech-lead")
      path = Path.join(dir, ".claude/settings.local.json")
      File.mkdir_p!(Path.dirname(path))

      File.write!(
        path,
        Jason.encode!(%{"permissions" => %{"allow" => ["Bash(ls)"]}, "model" => "opus"})
      )

      assert ClaudeCode.write_settings("dendral-tech-lead", ["push_master"], []) == :ok
      settings = path |> File.read!() |> Jason.decode!()

      assert settings["model"] == "opus"
      assert settings["permissions"]["allow"] == ["Bash(ls)"]
      refute "Bash(git push *master*)" in settings["permissions"]["deny"]
      assert "Bash(*zellij action*)" in settings["permissions"]["deny"]
      # conductor#173: the locked-files rule alone decides who changes AGENTS.md.
      refute Enum.any?(settings["permissions"]["deny"], &(&1 =~ "AGENTS.md"))
      assert [%{"hooks" => [prompt]}] = settings["hooks"]["UserPromptSubmit"]
      assert prompt["command"] =~ "'user_prompt_submit'"
      assert prompt["command"] =~ "tech-lead'"
    end

    test "each session sends each reply and each tool output to the scan (conductor#226)", %{
      tmp_dir: tmp
    } do
      for {account, name} <- [
            {"dendral-tech-lead", "tech-lead"},
            {"card-conductor-8", "conductor-8"}
          ] do
        assert ClaudeCode.write_settings(account, [], []) == :ok
        path = Path.join(tmp, "engineers/#{name}/.claude/settings.local.json")
        hooks = path |> File.read!() |> Jason.decode!() |> Map.fetch!("hooks")
        assert [%{"hooks" => [stop]}] = hooks["Stop"]
        assert stop["command"] =~ "'stop'"
        assert [%{"matcher" => "*", "hooks" => [post]}] = hooks["PostToolUse"]
        assert post["command"] =~ "'post_tool_use'"
      end
    end

    test "the allowed commands of a session are the Bash prefixes of its settings (conductor#226)",
         %{tmp_dir: tmp} do
      dir = Path.join(tmp, "engineers/tech-lead/.claude")
      File.mkdir_p!(dir)

      File.write!(
        Path.join(dir, "settings.json"),
        Jason.encode!(%{"permissions" => %{"allow" => ["Bash(make merge-card:*)", "Read(**)"]}})
      )

      File.write!(
        Path.join(dir, "settings.local.json"),
        Jason.encode!(%{
          "permissions" => %{"allow" => ["Bash(git push*)", "Bash(make merge-card:*)", "Bash(*)"]}
        })
      )

      assert ClaudeCode.allowed_commands("dendral-tech-lead") == ["make merge-card", "git push"]
      assert ClaudeCode.allowed_commands("card-conductor-8") == []
    end
  end

  describe "the state line (conductor#53)" do
    @hooks ~w(Notification PostToolUse PreToolUse SessionEnd Stop UserPromptSubmit)

    test "the start writes the six hooks to a file beside the clone, and claude reads it", %{
      dir: dir,
      tmp_dir: tmp
    } do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok

      hooks = Jason.decode!(File.read!(dir <> ".settings.json"))["hooks"]
      assert Enum.sort(Map.keys(hooks)) == @hooks
      assert [%{"matcher" => "permission_prompt"}] = hooks["Notification"]
      assert [%{"matcher" => "AskUserQuestion"}] = hooks["PreToolUse"]

      # After every tool, so the approval of a permission dialog ends its Stop when the tool has run.
      assert [post] = hooks["PostToolUse"]
      refute Map.has_key?(post, "matcher")
      assert [hook] = hooks["Stop"]
      refute Map.has_key?(hook, "matcher")
      assert File.stat!(dir <> ".settings.json").mode |> Bitwise.band(0o777) == 0o600
      assert File.read!(Path.join(tmp, "tmux.log")) =~ "--settings #{dir}.settings.json"

      # The hooks stay out of the clone, so the Engineer cannot commit them. The clone holds only the settings of the
      # tool policy (conductor#72), which git ignores: none of them writes the state line.
      local = Path.join(dir, ".claude/settings.local.json")
      refute File.read!(local) =~ ".state"
      assert File.read!(Path.join(dir, ".git/info/exclude")) =~ ".claude/settings.local.json"
    end

    test "each hook replaces the state line with one line: the time and the hook input", %{
      dir: dir
    } do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok

      [%{"hooks" => [%{"command" => command}]}] =
        Jason.decode!(File.read!(dir <> ".settings.json"))["hooks"]["Stop"]

      for input <- [~S({"hook_event_name":"UserPromptSubmit"}), ~S({"hook_event_name":"Stop"})] do
        {_out, 0} = System.cmd("sh", ["-c", "printf '%s' '#{input}' | sh -c \"$0\"", command])
      end

      assert [line] = String.split(File.read!(dir <> ".state"), "\n", trim: true)
      assert %{"at" => at, "input" => %{"hook_event_name" => "Stop"}} = Jason.decode!(line)
      assert is_integer(at)
      assert Path.wildcard(dir <> ".state*.tmp") == []
    end

    test "hooks that run at once each write a whole line, and leave no temporary file", %{
      dir: dir
    } do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok

      [%{"hooks" => [%{"command" => command}]}] =
        Jason.decode!(File.read!(dir <> ".settings.json"))["hooks"]["Stop"]

      # A long message keeps each hook writing for a while, so the hooks overlap; a shared temporary file then makes a
      # hook's `mv` fail, or moves another hook's half line.
      message = String.duplicate("a", 200_000)

      File.write!(
        dir <> ".input",
        Jason.encode!(%{"hook_event_name" => "Stop", "last_assistant_message" => message})
      )

      run =
        ~s|for i in $(seq 20); do (sh -c "$0" < "$1" \|\| echo failed) & done; wait|

      assert {"", 0} =
               System.cmd("sh", ["-c", run, command, dir <> ".input"], stderr_to_stdout: true)

      assert [line] = String.split(File.read!(dir <> ".state"), "\n", trim: true)
      assert %{"input" => %{"last_assistant_message" => ^message}} = Jason.decode!(line)
      assert Path.wildcard(dir <> ".state*.tmp") == []
    end

    test "a tool call replaces an asking line with the hook name and the time only, in a file of mode 600",
         %{
           dir: dir
         } do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok
      hooks = Jason.decode!(File.read!(dir <> ".settings.json"))["hooks"]

      HookRunner.run(hooks, "Notification", %{
        "hook_event_name" => "Notification",
        "notification_type" => "permission_prompt",
        "message" => "Claude needs your permission to use Bash"
      })

      HookRunner.run(hooks, "PostToolUse", %{
        "hook_event_name" => "PostToolUse",
        "tool_name" => "Bash",
        "tool_input" => %{"command" => "cat .env"},
        "tool_response" => %{"stdout" => "TOKEN=secret"}
      })

      line = File.read!(dir <> ".state")
      assert %{"at" => at, "hook" => "PostToolUse", "input" => input} = Jason.decode!(line)
      assert is_integer(at)
      assert input == %{"hook_event_name" => "PostToolUse"}
      refute line =~ "secret"
      assert File.stat!(dir <> ".state").mode |> Bitwise.band(0o777) == 0o600
      assert Path.wildcard(dir <> ".state*.tmp") == []
    end

    test "a tool call writes nothing over a line that is not an asking line", %{dir: dir} do
      assert ClaudeCode.start("conductor#7", prompt()) == :ok
      hooks = Jason.decode!(File.read!(dir <> ".settings.json"))["hooks"]

      prompt = %{"hook_event_name" => "UserPromptSubmit", "prompt" => "Go on. from=tech-lead"}
      HookRunner.run(hooks, "UserPromptSubmit", prompt)
      before = File.read!(dir <> ".state")

      HookRunner.run(hooks, "PostToolUse", %{
        "hook_event_name" => "PostToolUse",
        "tool_name" => "Read"
      })

      assert File.read!(dir <> ".state") == before
      assert %{"hook" => "UserPromptSubmit", "input" => ^prompt} = Jason.decode!(before)
    end

    test "a state file with a single quote in its path still gets its line", %{tmp_dir: tmp} do
      state = Path.join(tmp, "it's.state")
      settings = Path.join(tmp, "hooks.json")
      assert ClaudeCode.Settings.write_hooks(settings, state) == :ok

      [%{"hooks" => [%{"command" => command}]}] =
        Jason.decode!(File.read!(settings))["hooks"]["Stop"]

      {_out, 0} = System.cmd("sh", ["-c", "echo '{}' | sh -c \"$0\"", command])
      assert %{"input" => %{}} = Jason.decode!(File.read!(state))
    end

    test "engineers/0 lists each card-* session with its Card and its state line", %{
      dir: dir,
      tmp_dir: tmp
    } do
      sessions = [
        "card-conductor-7",
        "card-dendral-dashboard-12",
        "conductor",
        "card-x",
        "card-conductor-notes",
        "card-conductor-7b",
        "card--7"
      ]

      File.write!(Path.join(tmp, "sessions"), Enum.join(sessions, "\n") <> "\n")
      File.mkdir_p!(Path.dirname(dir))
      File.write!(dir <> ".state", ~S({"at":1,"input":{}}) <> "\n")

      assert ClaudeCode.engineers() == [
               {"conductor#7", "card-conductor-7", ~S({"at":1,"input":{}})},
               {"dendral-dashboard#12", "card-dendral-dashboard-12", nil}
             ]
    end

    test "engineers/0 is empty when tmux runs no server" do
      assert ClaudeCode.engineers() == []
    end
  end

  # The stand-in claude (test/fixtures/shell/claude) shows what Claude Code shows first in the clone.
  defp run_claude(dir, settings) do
    {out, 0} =
      System.cmd(Path.expand("test/fixtures/shell/claude"), ["the prompt"],
        cd: dir,
        env: [{"FAKE_CLAUDE_SETTINGS", settings}]
      )

    out
  end

  describe "stop/1 (conductor#58)" do
    setup do
      on_exit(fn -> System.delete_env("FAKE_TMUX_QUITS") end)
    end

    test "types /exit and Enter, and runs no kill-session when Claude Code quits", %{tmp_dir: tmp} do
      :ok = ClaudeCode.start("conductor#7", prompt())
      File.write!(Path.join(tmp, "tmux.log"), "")
      System.put_env("FAKE_TMUX_QUITS", "1")

      assert ClaudeCode.stop("conductor#7") == :ok

      log = File.read!(Path.join(tmp, "tmux.log"))

      assert log =~
               "send-keys -t =card-conductor-7: -l /exit\nsend-keys -t =card-conductor-7: Enter\n"

      refute log =~ "kill-session"
      refute ClaudeCode.running?("conductor#7")
    end

    test "runs kill-session after the wait when Claude Code does not quit", %{tmp_dir: tmp} do
      :ok = ClaudeCode.start("conductor#7", prompt())
      File.write!(Path.join(tmp, "tmux.log"), "")

      assert ClaudeCode.stop("conductor#7") == :ok

      [typed, killed] =
        String.split(
          File.read!(Path.join(tmp, "tmux.log")),
          "send-keys -t =card-conductor-7: Enter\n"
        )

      assert typed =~ "send-keys -t =card-conductor-7: -l /exit"
      assert killed =~ "kill-session -t =card-conductor-7"
      refute ClaudeCode.running?("conductor#7")
    end

    test "removes the clone and its trust entry, and keeps every other value", %{
      dir: dir,
      settings: settings
    } do
      :ok = ClaudeCode.start("conductor#7", prompt())
      other = %{"hasTrustDialogAccepted" => true}
      json = settings |> File.read!() |> Jason.decode!() |> put_in(["projects", "/other"], other)
      File.write!(settings, Jason.encode!(json))

      assert ClaudeCode.stop("conductor#7") == :ok

      refute File.exists?(dir)
      projects = settings |> File.read!() |> Jason.decode!() |> Map.fetch!("projects")
      assert projects == %{"/other" => other}
    end

    test "a clone with a change that is not committed stays, with its trust entry", %{
      dir: dir,
      settings: settings
    } do
      :ok = ClaudeCode.start("conductor#7", prompt())
      File.write!(Path.join(dir, "work.txt"), "unpushed work")

      assert ClaudeCode.stop("conductor#7") == :ok

      assert File.read!(Path.join(dir, "work.txt")) == "unpushed work"
      assert settings |> File.read!() |> Jason.decode!() |> get_in(["projects", Path.expand(dir)])
      refute ClaudeCode.running?("conductor#7")
    end

    test "a clone with a commit that no remote branch holds stays; a pushed commit, even rebased, does not",
         %{
           dir: dir
         } do
      :ok = ClaudeCode.start("conductor#7", prompt())

      git = fn args ->
        {_out, 0} = System.cmd("git", ["-C", dir | args], stderr_to_stdout: true)
      end

      git.([
        "-c",
        "user.name=e",
        "-c",
        "user.email=e@x",
        "commit",
        "--allow-empty",
        "-q",
        "-m",
        "work"
      ])

      assert ClaudeCode.stop("conductor#7") == :ok
      assert File.dir?(dir)

      # The Engineer pushed its branch: the merged pull request holds the work, whatever its commit IDs on master.
      git.(["push", "-q", "origin", "HEAD:refs/heads/7-work"])
      git.(["fetch", "-q", "origin"])

      assert ClaudeCode.stop("conductor#7") == :ok
      refute File.exists?(dir)
    end

    test "a clone that git cannot read stays, as work that may not be pushed", %{dir: dir} do
      :ok = ClaudeCode.start("conductor#7", prompt())
      File.rm!(Path.join([dir, ".git", "HEAD"]))

      assert ClaudeCode.stop("conductor#7") == :ok
      assert File.dir?(Path.join(dir, ".git"))
    end

    test "a second stop, with no session and no clone, changes nothing", %{tmp_dir: tmp} do
      :ok = ClaudeCode.start("conductor#7", prompt())
      System.put_env("FAKE_TMUX_QUITS", "1")
      assert ClaudeCode.stop("conductor#7") == :ok
      File.write!(Path.join(tmp, "tmux.log"), "")

      assert ClaudeCode.stop("conductor#7") == :ok
      assert File.read!(Path.join(tmp, "tmux.log")) == "has-session -t =card-conductor-7\n"
    end
  end

  describe "restart/3 (conductor#212)" do
    setup do
      System.put_env("FAKE_TMUX_QUITS", "1")
      on_exit(fn -> System.delete_env("FAKE_TMUX_QUITS") end)
    end

    test "ends the session, keeps the clone, and starts claude again in it on the model it names",
         %{
           dir: dir,
           tmp_dir: tmp
         } do
      :ok = ClaudeCode.start("conductor#7", prompt())
      File.write!(Path.join(dir, "work.txt"), "unpushed work")
      File.write!(Path.join(tmp, "tmux.log"), "")

      assert ClaudeCode.restart("conductor#7", prompt(), "sonnet") == :ok

      log = File.read!(Path.join(tmp, "tmux.log"))
      assert log =~ "send-keys -t =card-conductor-7: -l /exit\n"

      assert log =~
               "--settings #{dir}.settings.json --model sonnet You are the Engineer of Card conductor#7."

      assert File.read!(Path.join(dir, "work.txt")) == "unpushed work"
      assert ClaudeCode.running?("conductor#7")
    end

    test "a restart with no model keeps the model of the last restart that named one", %{
      tmp_dir: tmp
    } do
      :ok = ClaudeCode.start("conductor#7", prompt())
      :ok = ClaudeCode.restart("conductor#7", prompt(), "haiku")
      File.write!(Path.join(tmp, "tmux.log"), "")

      :ok = ClaudeCode.restart("conductor#7", prompt(), nil)
      assert File.read!(Path.join(tmp, "tmux.log")) =~ " --model haiku You are the Engineer"
    end

    test "the stop forgets the model: the next start runs the default model", %{tmp_dir: tmp} do
      :ok = ClaudeCode.restart("conductor#7", prompt(), "haiku")
      :ok = ClaudeCode.stop("conductor#7")
      File.write!(Path.join(tmp, "tmux.log"), "")

      :ok = ClaudeCode.start("conductor#7", prompt())
      refute File.read!(Path.join(tmp, "tmux.log")) =~ "--model"
    end

    test "with no session, it starts the Engineer" do
      assert ClaudeCode.restart("conductor#7", prompt(), nil) == :ok
      assert ClaudeCode.running?("conductor#7")
    end

    test "the models come from the config" do
      config = Config.Reader.read!("config/config.exs", env: :prod)[:conductor][ClaudeCode]
      assert config[:models] == ["opus", "sonnet", "haiku"]
    end
  end

  # The first prompt of conductor#7, which the Engineer Adapter fills and passes to the module (conductor#103).
  defp prompt, do: Prompts.fill("engineer/first", card: "conductor#7", number: "7")
end
