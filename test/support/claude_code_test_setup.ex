defmodule Conductor.Adapters.AISession.ClaudeCode.TestSetup do
  @moduledoc """
  The test setup of the Claude Code AI Session Adapter (lib/conductor/adapters/ai_session/claude_code.ex): it runs the
  real adapter in a temporary folder, for the feature tests of conductor#27 and conductor#44. The Owner's board
  actions are in test/support/board_actions.ex.

  The clone runs the real `git` on a repo in the temporary folder. CI has no `tmux` and no `claude`, so two stand-in
  scripts take their place (test/fixtures/shell): the tmux records each call, runs the claude in the clone and keeps
  what it shows, and the claude shows the dialogs of Claude Code when the settings file of its home has not accepted
  them. A test makes no Linux user (conductor#107): the stand-in sudo records each call and runs it as the user of the
  test, and the root helper runs in its own test mode, with the homes in the temporary folder.
  The caller is not async: `setup/1` names the Engineer in the app's config and puts the stand-ins first on the PATH
  of the whole VM.
  """

  # Its own top-level boundary, outside the boundary of the Adapters: it is test-only, and only the feature tests
  # call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Adapters,
      Conductor.Adapters.GitHost.Fake,
      Conductor.Tokens
    ],
    exports: []

  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Tokens

  @envs ~w(FAKE_TMUX_LOG FAKE_TMUX_SESSIONS FAKE_TMUX_SCREENS FAKE_SUDO_LOG SESSION_USER_TEST
           SESSION_USER_HOMEBASE SESSION_USER_EXIT_WAIT SESSION_USER_GRACE)

  @doc """
  Makes ClaudeCode the Engineer of the app on a new origin repo in `tmp`, and adds a new Card to the test GitHost.
  Each scenario has its own Card, because the StateKeeper keeps the Cards of the earlier scenarios.
  """
  def setup(tmp) do
    restore_on_exit()
    paths = paths(tmp)
    File.mkdir_p!(paths.screens)
    File.mkdir_p!(paths.homes)
    {_out, 0} = System.cmd("git", ["init", "--quiet", Path.join(paths.origin, "conductor.git")])
    stand_ins(paths)

    number = System.unique_integer([:positive])
    Fake.add_card("conductor##{number}")
    home = Path.join(paths.homes, "card-conductor-#{number}")

    Map.merge(paths, %{
      card: "conductor##{number}",
      home: home,
      clone: Path.join(home, "conductor-#{number}"),
      card_settings: Path.join(home, ".claude.json"),
      screen: Path.join(paths.screens, "card-conductor-#{number}")
    })
  end

  defp paths(tmp) do
    %{
      origin: Path.join(tmp, "origin"),
      folder: Path.join(tmp, "engineers"),
      settings: Path.join(tmp, "claude.json"),
      screens: Path.join(tmp, "screens"),
      tmux_log: Path.join(tmp, "tmux.log"),
      sessions: Path.join(tmp, "sessions"),
      homes: Path.join(tmp, "homes"),
      sudo_log: Path.join(tmp, "sudo.log"),
      login: Path.join(tmp, "claude-login.json")
    }
  end

  # ClaudeCode on the folders of `paths`, and the stand-ins first on the PATH, with their values.
  defp stand_ins(paths) do
    path = Path.expand("test/fixtures/shell") <> ":" <> System.get_env("PATH")
    System.put_env("PATH", path)

    use_claude_code(
      folder: paths.folder,
      repo_base: paths.origin,
      claude_settings: paths.settings,
      keys_pause: 0,
      homes: paths.homes,
      claude_login: paths.login,
      user_env: [{"PATH", path}]
    )

    values = [
      paths.tmux_log,
      paths.sessions,
      paths.screens,
      paths.sudo_log,
      "1",
      paths.homes,
      "0",
      "0"
    ]

    Enum.each(Enum.zip(@envs, values), fn {name, value} -> System.put_env(name, value) end)
  end

  @doc """
  The Card users of a test that starts no Engineer (conductor#107): the homes in `tmp/homes`, the stand-in sudo first on
  the PATH, and the root helper in its test mode. The config, the PATH and the values go back when the test ends. Gives
  the folder of the homes.
  """
  def card_users(tmp) do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    path = System.get_env("PATH")
    homes = Path.join(tmp, "homes")
    File.mkdir_p!(homes)
    stand_ins = Path.expand("test/fixtures/shell") <> ":" <> path
    System.put_env("PATH", stand_ins)
    System.put_env("SESSION_USER_TEST", "1")
    System.put_env("SESSION_USER_HOMEBASE", homes)
    users = [homes: homes, user_env: [{"PATH", stand_ins}]]
    Application.put_env(:conductor, ClaudeCode, Keyword.merge(config, users))

    on_exit(fn ->
      now = Application.fetch_env!(:conductor, ClaudeCode)

      Application.put_env(
        :conductor,
        ClaudeCode,
        Keyword.merge(now, Keyword.take(config, [:homes, :user_env]))
      )

      System.put_env("PATH", path)
      Enum.each(~w(SESSION_USER_TEST SESSION_USER_HOMEBASE), &System.delete_env/1)
    end)

    homes
  end

  @doc """
  The home of the Linux user of `card` in `homes`, as a start leaves it for the tool policy: the hook script and the
  report in `~/.hooks/`, and a new Engineer token of the Card in `~/.tokens/<repo>-<n>`. Gives the home.
  """
  def card_home(homes, card) do
    dash = String.replace(card, "#", "-")
    home = Path.join(homes, "card-" <> dash)

    for file <- ~w(api_hook.sh session_end.exs) do
      target = Path.join([home, ".hooks", file])
      File.mkdir_p!(Path.dirname(target))
      File.cp!(Application.app_dir(:conductor, "priv/adapters/claude_code/" <> file), target)
      File.chmod!(target, 0o755)
    end

    token = Path.join([home, ".tokens", dash])
    File.mkdir_p!(Path.dirname(token))
    File.write!(token, Conductor.Tokens.engineer(card))
    File.chmod!(home, 0o700)
    home
  end

  @doc """
  Writes `text` to the file `path` in a Card's home, mode 700, which the root helper then takes as the home of a user
  that exists.
  """
  def write_home(path, text) do
    File.mkdir_p!(Path.dirname(path))
    File.chmod!(Path.dirname(path), 0o700)
    File.write!(path, text)
  end

  # Puts back the app's Engineer, its tools, its config and the PATH, and deletes the values of the stand-ins, when the
  # test ends.
  defp restore_on_exit do
    engineer = Application.fetch_env!(:conductor, :ai_session)
    tools = Application.fetch_env!(:conductor, :ai_session_tools)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    path = System.get_env("PATH")

    on_exit(fn ->
      Application.put_env(:conductor, :ai_session, engineer)
      Application.put_env(:conductor, :ai_session_tools, tools)
      Application.put_env(:conductor, ClaudeCode, config)
      System.put_env("PATH", path)
      Enum.each(@envs, &System.delete_env/1)
    end)
  end

  @doc """
  Writes the settings of the TechLead's session in `tmp`, with its hook on the API at `api_url` and the give-up time
  `hook_secs`, and gives the settings and the session folder, as `Conductor.Test.HookServer.run_hook/3` takes them.
  `write` writes the settings, as `ClaudeCode.write_settings(:tech_lead, [], [])` does: the caller names it, since
  ClaudeCode is inside the boundary of the Adapters. The caller saves the config of ClaudeCode and puts it back after.
  """
  def tech_lead_hooks(tmp, api_url, hook_secs, write) do
    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config,
        folder: Path.join(tmp, "engineers"),
        api_urls: [api_url],
        hook_secs: hook_secs
      )
    )

    :ok = Tokens.write_tech_lead()
    :ok = write.()
    dir = Path.join([tmp, "engineers", "tech-lead"])
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    %{settings: settings, dir: dir}
  end

  # ClaudeCode as the Engineer and the only tool of the app, with `settings` over its config.
  defp use_claude_code(settings) do
    Application.put_env(:conductor, :ai_session, ClaudeCode)
    Application.put_env(:conductor, :ai_session_tools, %{"claude_code" => ClaudeCode})
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.merge(config, settings))
  end
end
