defmodule Conductor.Features.Conductor27Test do
  # dendral/conductor#27: a new Engineer starts its work with no Claude Code dialog on its screen.
  # Each step runs the board reconcile on the test GitHost (test/support/fake_git_host.ex) with the real Claude Code
  # Engineer and its stand-ins (test/support/claude_code_test_setup.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-27.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.Engineer
  alias Conductor.Adapters.Engineer.ClaudeCode.TestSetup
  alias Conductor.FakeGitHost

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeGitHost)
    {:ok, TestSetup.setup(tmp)}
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

  # The fake tmux runs the fake claude to its end before new-session returns, so the screen is final at once; the
  # 30 s of the Card hold no wait here.
  defp assert_at_work(screen, card) do
    shown = File.read!(screen)
    assert shown =~ "Working on: You are the Engineer of Card #{card}."
    refute shown =~ "trust"
    refute shown =~ "Allow this read"
  end
end
