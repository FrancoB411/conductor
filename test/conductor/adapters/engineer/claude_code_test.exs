defmodule Conductor.Adapters.Engineer.ClaudeCodeTest do
  @moduledoc """
  The Claude Code module of the Engineer Adapter builds its commands in Elixir and runs them
  (lib/conductor/adapters/engineer/claude_code.ex). The clone runs the real `git` on a repo in a temporary folder. CI
  has no `tmux`, so a stand-in script (test/fixtures/shell/tmux) records each `tmux` call.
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
      repo_base: origin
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

    {:ok, %{dir: Path.join([tmp, "engineers", "conductor-7"]), origin: origin}}
  end

  test "the commands clone the Card's repo, then start claude in a session named for the Card", %{
    dir: dir,
    origin: origin
  } do
    assert [
             {:git, ["clone", "--quiet", clone_url, ^dir]},
             {:tmux,
              ["new-session", "-d", "-s", "card-conductor-7", "-c", ^dir, "claude", prompt]}
           ] = ClaudeCode.commands("conductor#7")

    assert clone_url == "#{origin}/conductor.git"
    assert prompt =~ "conductor#7"
  end

  test "the default clone folder and repo come from config/config.exs, with no environment value" do
    config = Config.Reader.read!("config/config.exs", env: :prod)[:conductor][ClaudeCode]
    assert config[:folder] == "/var/lib/conductor/engineers"
    assert config[:repo_base] == "ssh://git@dendral-git/dendral"
  end

  test "starts the Engineer once: the clone and the session, then running?/1 finds the session",
       %{dir: dir, tmp_dir: tmp} do
    refute ClaudeCode.running?("conductor#7")
    assert ClaudeCode.start("conductor#7") == :ok
    assert File.dir?(Path.join(dir, ".git"))
    assert ClaudeCode.running?("conductor#7")
    refute ClaudeCode.running?("conductor#77")

    log = File.read!(Path.join(tmp, "tmux.log"))
    assert log =~ "new-session -d -s card-conductor-7 -c #{dir} claude"
    assert log =~ "has-session -t =card-conductor-77"
  end

  test "a folder that holds a clone stays as it is: the commands only start the session", %{
    dir: dir
  } do
    assert ClaudeCode.start("conductor#7") == :ok
    File.write!(Path.join(dir, "work.txt"), "unpushed work")

    assert [{:tmux, ["new-session" | _args]}] = ClaudeCode.commands("conductor#7")
    assert File.read!(Path.join(dir, "work.txt")) == "unpushed work"
  end

  test "a command that fails stops the start, and the error names its program and output", %{
    tmp_dir: tmp
  } do
    Application.put_env(:conductor, ClaudeCode,
      folder: Path.join(tmp, "engineers"),
      repo_base: Path.join(tmp, "none")
    )

    assert {:error, {:git, 128, out}} = ClaudeCode.start("conductor#7")
    assert out =~ "none"
    refute File.exists?(Path.join(tmp, "tmux.log"))
  end
end
