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

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    path = System.get_env("PATH")
    origin = Path.join(tmp, "origin")
    {_out, 0} = System.cmd("git", ["init", "--quiet", Path.join(origin, "conductor.git")])

    Application.put_env(:conductor, ClaudeCode,
      folder: Path.join(tmp, "engineers"),
      repo_base: origin,
      claude_settings: Path.join(tmp, "claude.json")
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
    assert ClaudeCode.start("conductor#7") == :ok

    assert {"#{origin}/conductor.git\n", 0} ==
             System.cmd("git", ["-C", dir, "remote", "get-url", "origin"])

    assert [session] = String.split(File.read!(Path.join(tmp, "tmux.log")), "\n", trim: true)

    assert session =~
             "new-session -d -s card-conductor-7 -c #{dir} claude --name card-conductor-7 " <>
               "--remote-control card-conductor-7 "

    assert session =~ "conductor#7."
  end

  test "the default clone folder and repo come from config/config.exs, with no environment value" do
    config = Config.Reader.read!("config/config.exs", env: :prod)[:conductor][ClaudeCode]
    assert config[:folder] == "/var/lib/conductor/engineers"
    assert config[:repo_base] == "ssh://git@dendral-git/dendral"
    assert config[:claude_settings] == "~/.claude.json"
  end

  test "starts the Engineer once: the clone and the session, then running?/1 finds the session",
       %{dir: dir, tmp_dir: tmp} do
    refute ClaudeCode.running?("conductor#7")
    assert ClaudeCode.start("conductor#7") == :ok
    assert File.dir?(Path.join(dir, ".git"))
    assert ClaudeCode.running?("conductor#7")
    refute ClaudeCode.running?("conductor#77")

    log = File.read!(Path.join(tmp, "tmux.log"))

    assert log =~
             "new-session -d -s card-conductor-7 -c #{dir} claude --name card-conductor-7 " <>
               "--remote-control card-conductor-7 You are the Engineer of Card conductor#7."

    assert log =~ "has-session -t =card-conductor-77"
  end

  test "a folder that holds a clone stays as it is: the start only starts the session", %{
    dir: dir,
    tmp_dir: tmp
  } do
    assert ClaudeCode.start("conductor#7") == :ok
    File.write!(Path.join(dir, "work.txt"), "unpushed work")
    # The session ends, so the stand-in tmux starts it again.
    File.write!(Path.join(tmp, "sessions"), "")
    File.rm!(Path.join(tmp, "tmux.log"))

    assert ClaudeCode.start("conductor#7") == :ok
    assert File.read!(Path.join(tmp, "tmux.log")) =~ ~r/\Anew-session -d -s card-conductor-7 /
    assert File.read!(Path.join(dir, "work.txt")) == "unpushed work"
  end

  test "a command that fails stops the start, and the error names its program and output", %{
    tmp_dir: tmp
  } do
    Application.put_env(:conductor, ClaudeCode,
      folder: Path.join(tmp, "engineers"),
      repo_base: Path.join(tmp, "none"),
      claude_settings: Path.join(tmp, "claude.json")
    )

    assert {:error, {:git, 128, out}} = ClaudeCode.start("conductor#7")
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

    assert ClaudeCode.start("conductor#7") == :ok

    assert Jason.decode!(File.read!(settings)) == %{
             "projects" => %{
               dir => %{"allowedTools" => ["Bash"], "hasTrustDialogAccepted" => true},
               "/home/a" => %{"x" => 1}
             },
             "mcpServers" => %{"gitea" => %{"type" => "http"}},
             "theme" => "dark",
             "hasSeenAutoModeOutsideReadPrompt" => true
           }

    assert Bitwise.band(File.stat!(settings).mode, 0o777) == 0o640
  end

  test "with no settings file, the start writes one with only the two values, with mode 600", %{
    settings: settings,
    dir: dir
  } do
    assert ClaudeCode.start("conductor#7") == :ok

    assert Jason.decode!(File.read!(settings)) == %{
             "projects" => %{dir => %{"hasTrustDialogAccepted" => true}},
             "hasSeenAutoModeOutsideReadPrompt" => true
           }

    assert Bitwise.band(File.stat!(settings).mode, 0o777) == 0o600
  end

  for {name, text} <- [
        {"a JSON list", "[1, 2]"},
        {"not JSON", "{oops"},
        {"a projects that is not an object", ~s({"projects": []})}
      ] do
    test "a settings file that holds #{name} starts no session, and the error names the file", %{
      settings: settings,
      tmp_dir: tmp
    } do
      File.write!(settings, unquote(text))

      assert {:error, {:claude_settings, ^settings, _reason}} = ClaudeCode.start("conductor#7")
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

    assert {:error, {:claude_settings, ^settings, :eisdir}} = ClaudeCode.start("conductor#7")
    refute File.exists?(settings)
    refute File.exists?(Path.join(tmp, "tmux.log"))
  end
end
