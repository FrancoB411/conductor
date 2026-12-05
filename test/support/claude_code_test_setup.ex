defmodule Conductor.Adapters.Engineer.ClaudeCode.TestSetup do
  @moduledoc """
  The test setup of the Claude Code Engineer Adapter (lib/conductor/adapters/engineer/claude_code.ex): it runs the
  real adapter in a temporary folder, for the feature tests of conductor#27 and conductor#44. The Owner's board
  actions are in test/support/board_actions.ex.

  The clone runs the real `git` on a repo in the temporary folder. CI has no `tmux` and no `claude`, so two stand-in
  scripts take their place (test/fixtures/shell): the tmux records each call, runs the claude in the clone and keeps
  what it shows, and the claude shows the dialogs of Claude Code when the settings file has not accepted them.
  The caller is not async: `setup/1` names the Engineer in the app's config and puts the stand-ins first on the PATH
  of the whole VM.
  """

  # Its own top-level boundary, outside the boundary of the Adapters: it is test-only, and only the feature tests
  # call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters, Conductor.Adapters.GitHost.Fake],
    exports: []

  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Conductor.Adapters.Engineer.ClaudeCode
  alias Conductor.Adapters.GitHost.Fake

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
    tmux_log = Path.join(tmp, "tmux.log")
    sessions = Path.join(tmp, "sessions")
    File.mkdir_p!(screens)
    {_out, 0} = System.cmd("git", ["init", "--quiet", Path.join(origin, "conductor.git")])

    use_claude_code(folder: folder, repo_base: origin, claude_settings: settings, keys_pause: 0)

    System.put_env("PATH", Path.expand("test/fixtures/shell") <> ":" <> System.get_env("PATH"))
    values = [tmux_log, sessions, screens, settings]
    Enum.each(Enum.zip(@envs, values), fn {name, value} -> System.put_env(name, value) end)

    number = System.unique_integer([:positive])
    Fake.add_card("conductor##{number}")

    %{
      card: "conductor##{number}",
      origin: origin,
      folder: folder,
      settings: settings,
      sessions: sessions,
      tmux_log: tmux_log,
      screen: Path.join(screens, "card-conductor-#{number}")
    }
  end

  # Puts back the app's Engineer, its tools, its config and the PATH, and deletes the values of the stand-ins, when the
  # test ends.
  defp restore_on_exit do
    engineer = Application.fetch_env!(:conductor, :engineer)
    tools = Application.fetch_env!(:conductor, :engineer_tools)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    path = System.get_env("PATH")

    on_exit(fn ->
      Application.put_env(:conductor, :engineer, engineer)
      Application.put_env(:conductor, :engineer_tools, tools)
      Application.put_env(:conductor, ClaudeCode, config)
      System.put_env("PATH", path)
      Enum.each(@envs, &System.delete_env/1)
    end)
  end

  # ClaudeCode as the Engineer and the only tool of the app, with `settings` over its config.
  defp use_claude_code(settings) do
    Application.put_env(:conductor, :engineer, ClaudeCode)
    Application.put_env(:conductor, :engineer_tools, %{"claude_code" => ClaudeCode})
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.merge(config, settings))
  end
end
