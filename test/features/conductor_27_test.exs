defmodule Conductor.Features.Conductor27Test do
  # dendral/conductor#27: a new Engineer starts its work with no Claude Code dialog on its screen.
  # Each step runs the board reconcile on the test GitHost (test/support/fake_git_host.ex) with the real Claude Code
  # Engineer. The clone runs the real `git` on a repo in a temporary folder. CI has no `tmux` and no `claude`, so two
  # stand-in scripts take their place (test/fixtures/shell): the tmux runs the claude in the clone and keeps what it
  # shows, and the claude shows the dialogs of Claude Code when the settings file has not accepted them.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-27.feature"

  alias Conductor.Adapters.Engineer
  alias Conductor.Adapters.Engineer.ClaudeCode
  alias Conductor.FakeGitHost
  alias Conductor.Inputs.Sensors.Board

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeGitHost)

    engineer = Application.fetch_env!(:conductor, :engineer)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    path = System.get_env("PATH")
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

    System.put_env("PATH", Path.expand("test/fixtures/shell") <> ":" <> path)
    System.put_env("FAKE_TMUX_LOG", Path.join(tmp, "tmux.log"))
    System.put_env("FAKE_TMUX_SESSIONS", Path.join(tmp, "sessions"))
    System.put_env("FAKE_TMUX_SCREENS", screens)
    System.put_env("FAKE_CLAUDE_SETTINGS", settings)

    on_exit(fn ->
      Application.put_env(:conductor, :engineer, engineer)
      Application.put_env(:conductor, ClaudeCode, config)
      System.put_env("PATH", path)

      Enum.each(
        ~w(FAKE_TMUX_LOG FAKE_TMUX_SESSIONS FAKE_TMUX_SCREENS FAKE_CLAUDE_SETTINGS),
        &System.delete_env/1
      )
    end)

    # Each scenario has its own Card, because the StateKeeper keeps the Cards of the earlier scenarios.
    number = System.unique_integer([:positive])
    FakeGitHost.add_card("conductor##{number}")

    {:ok,
     %{
       card: "conductor##{number}",
       folder: folder,
       settings: settings,
       screen: Path.join(screens, "card-conductor-#{number}")
     }}
  end

  # Scenario: A new Engineer starts with no trust dialog

  defgiven ~r/^the Engineer folder that Claude Code does not trust yet\z/, _, %{
    settings: settings
  } do
    refute File.exists?(settings)
    :ok
  end

  defwhen ~r/^the Owner drags a Card into Build\z/, _, %{card: card} do
    drag_into_build(card)
  end

  defthen ~r/^the Engineer's session shows the Card's first prompt at work, and no trust dialog\z/,
          _,
          %{
            card: card,
            screen: screen
          } do
    assert_at_work(screen, card)
  end

  # Scenario: A second Engineer starts with no trust dialog

  defgiven ~r/^the Engineer folder that Claude Code trusts\z/, _, %{
    settings: settings,
    folder: folder
  } do
    File.write!(
      settings,
      ~s({"hasSeenAutoModeOutsideReadPrompt": true, "projects": {"#{folder}": {"hasTrustDialogAccepted": true}}}\n)
    )

    {:ok, %{before: File.read!(settings)}}
  end

  defwhen ~r/^the Owner drags a second Card into Build\z/, _, %{card: card} do
    drag_into_build(card)
  end

  defthen ~r/^its Engineer starts with no trust dialog, and Conductor changes no Claude Code setting\z/,
          _,
          %{
            card: card,
            screen: screen,
            settings: settings,
            before: before
          } do
    assert_at_work(screen, card)
    assert File.read!(settings) == before
  end

  # Scenario: Conductor keeps every other Claude Code setting

  defgiven ~r/^a Claude Code settings file with other projects, MCP servers and a login\z/, _, %{
    settings: settings
  } do
    values = %{
      "projects" => %{
        "/home/franco/projects/harness" => %{
          "hasTrustDialogAccepted" => true,
          "allowedTools" => []
        }
      },
      "mcpServers" => %{"gitea" => %{"type" => "http", "url" => "http://127.0.0.1:8080/mcp"}},
      "oauthAccount" => %{"accountUuid" => "00000000-0000-0000-0000-000000000001"},
      "hasCompletedOnboarding" => true
    }

    File.write!(settings, Jason.encode!(values))
    {:ok, %{values: values}}
  end

  defwhen ~r/^Conductor starts an Engineer\z/, _, %{card: card} do
    assert Engineer.start(card) == :ok
    :ok
  end

  defthen ~r/^the file holds the same values as before, plus the trust of the Engineer folder\z/,
          _,
          %{
            settings: settings,
            values: values,
            folder: folder
          } do
    expected =
      values
      |> put_in(["projects", folder], %{"hasTrustDialogAccepted" => true})
      |> Map.put("hasSeenAutoModeOutsideReadPrompt", true)

    assert Jason.decode!(File.read!(settings)) == expected
  end

  defp drag_into_build(card) do
    FakeGitHost.move(card, "Build")
    :ok = Board.read_all()
    # ObanUniqueJob runs each Command it holds (Oban runs no queue in the tests: config/test.exs).
    Oban.drain_queue(queue: :default)
    :ok
  end

  # The fake tmux runs the fake claude to its end before new-session returns, so the screen is final at once; the
  # 30 s of the Card hold no wait here.
  defp assert_at_work(screen, card) do
    shown = File.read!(screen)
    assert shown =~ "Working on: You are the Engineer of Card #{card}."
    refute shown =~ "trust"
    refute shown =~ "Allow this read"
  end
end
