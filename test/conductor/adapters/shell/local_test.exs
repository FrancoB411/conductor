defmodule Conductor.Adapters.Shell.LocalTest do
  @moduledoc """
  The local Shell runs `git` and `tmux` (lib/conductor/adapters/shell/local.ex). The clone runs the real `git` on a
  repo in a temporary folder. CI has no `tmux`, so a stand-in script (test/fixtures/shell/tmux) records each call.
  """

  # Not async: the test names the stand-in tmux in the app's config and in the environment.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Shell.Local

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    config = Application.get_env(:conductor, Local, [])
    Application.put_env(:conductor, Local, tmux: Path.expand("test/fixtures/shell/tmux"))
    System.put_env("FAKE_TMUX_LOG", Path.join(tmp, "tmux.log"))
    System.put_env("FAKE_TMUX_SESSIONS", Path.join(tmp, "sessions"))

    on_exit(fn ->
      Application.put_env(:conductor, Local, config)
      System.delete_env("FAKE_TMUX_LOG")
      System.delete_env("FAKE_TMUX_SESSIONS")
    end)

    :ok
  end

  test "clones a repo into a new folder, and keeps a folder that holds a clone", %{tmp_dir: tmp} do
    origin = Path.join(tmp, "origin")
    {_out, 0} = System.cmd("git", ["init", "--quiet", origin])
    dir = Path.join([tmp, "engineers", "conductor-7"])

    assert Local.clone(origin, dir) == :ok
    assert File.dir?(Path.join(dir, ".git"))

    File.write!(Path.join(dir, "work.txt"), "unpushed work")
    assert Local.clone(origin, dir) == :ok
    assert File.read!(Path.join(dir, "work.txt")) == "unpushed work"
  end

  test "a clone that fails is an error that names git and its output", %{tmp_dir: tmp} do
    assert {:error, {"git", 128, out}} =
             Local.clone(Path.join(tmp, "no-repo"), Path.join(tmp, "x"))

    assert out =~ "no-repo"
  end

  test "starts a detached session in the folder with the command, and then finds it", %{
    tmp_dir: tmp
  } do
    refute Local.session?("card-conductor-7")
    assert Local.start_session("card-conductor-7", tmp, "engineer --go") == :ok
    assert Local.session?("card-conductor-7")

    assert File.read!(Path.join(tmp, "tmux.log")) =~
             "new-session -d -s card-conductor-7 -c #{tmp} engineer --go"

    assert {:error, {_tmux, 1, "duplicate session: card-conductor-7"}} =
             Local.start_session("card-conductor-7", tmp, "engineer --go")
  end

  test "finds a session by its exact name only", %{tmp_dir: tmp} do
    assert Local.start_session("card-conductor-17", tmp, "engineer") == :ok
    refute Local.session?("card-conductor-1")
    assert File.read!(Path.join(tmp, "tmux.log")) =~ "has-session -t =card-conductor-1"
  end
end
