defmodule Conductor.ClaudeCodeEngineer do
  @moduledoc """
  Runs the real Claude Code Engineer (lib/conductor/adapters/engineer/claude_code.ex) in a temporary folder, for the
  feature tests of conductor#27 and conductor#44.

  The clone runs the real `git` on a repo in the temporary folder. CI has no `tmux` and no `claude`, so two stand-in
  scripts take their place (test/fixtures/shell): the tmux records each call, runs the claude in the clone and keeps
  what it shows, and the claude shows the dialogs of Claude Code when the settings file has not accepted them.
  The caller is not async: `setup/1` names the Engineer in the app's config and puts the stand-ins first on the PATH
  of the whole VM.
  """

  # Its own top-level boundary: only the feature tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters, Conductor.FakeGitHost, Conductor.Inputs],
    exports: []

  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Conductor.Adapters.Engineer.ClaudeCode
  alias Conductor.FakeGitHost
  alias Conductor.Inputs.Sensors.Board

  @envs ~w(FAKE_TMUX_LOG FAKE_TMUX_SESSIONS FAKE_TMUX_SCREENS FAKE_CLAUDE_SETTINGS)

  @doc """
  Makes ClaudeCode the Engineer of the app on a new origin repo in `tmp`, and adds a new Card to the test GitHost.
  Each scenario has its own Card, because the StateKeeper keeps the Cards of the earlier scenarios.
  """
  def setup(tmp) do
    restore_on_exit()
    origin = Path.join(tmp, "origin")
    folder = Path.join(tmp, "engineers")
    settings = Path.join(tmp, "claude.json")
    screens = Path.join(tmp, "screens")
    File.mkdir_p!(screens)
    {_out, 0} = System.cmd("git", ["init", "--quiet", Path.join(origin, "conductor.git")])

    Application.put_env(:conductor, :engineer, ClaudeCode)

    Application.put_env(:conductor, ClaudeCode,
      folder: folder,
      repo_base: origin,
      claude_settings: settings
    )

    System.put_env("PATH", Path.expand("test/fixtures/shell") <> ":" <> System.get_env("PATH"))
    values = [Path.join(tmp, "tmux.log"), Path.join(tmp, "sessions"), screens, settings]
    Enum.each(Enum.zip(@envs, values), fn {name, value} -> System.put_env(name, value) end)

    number = System.unique_integer([:positive])
    FakeGitHost.add_card("conductor##{number}")

    %{
      card: "conductor##{number}",
      origin: origin,
      folder: folder,
      settings: settings,
      tmux_log: Path.join(tmp, "tmux.log"),
      screen: Path.join(screens, "card-conductor-#{number}")
    }
  end

  # Puts back the app's Engineer, its config and the PATH, and deletes the values of the stand-ins, when the test ends.
  defp restore_on_exit do
    engineer = Application.fetch_env!(:conductor, :engineer)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    path = System.get_env("PATH")

    on_exit(fn ->
      Application.put_env(:conductor, :engineer, engineer)
      Application.put_env(:conductor, ClaudeCode, config)
      System.put_env("PATH", path)
      Enum.each(@envs, &System.delete_env/1)
    end)
  end

  @doc "Moves `card` into Build on the test GitHost, runs the board reconcile, and runs each Command it picks."
  def drag_into_build(card) do
    FakeGitHost.move(card, "Build")
    :ok = Board.read_all()
    # ObanUniqueJob runs each Command it holds (Oban runs no queue in the tests: config/test.exs).
    Oban.drain_queue(queue: :default)
    :ok
  end
end
