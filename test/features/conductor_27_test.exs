defmodule Conductor.Features.Conductor27Test do
  # dendral/conductor#27 and dendral/conductor#42: a new Engineer starts its work with no Claude Code dialog on its
  # screen, because Conductor trusts the Engineer's own clone. Each Engineer runs as its Card's Linux user
  # (conductor#107), so "the settings file" is the Claude Code settings file of that user, `~/.claude.json` in its home,
  # and the Engineer folder is that home, which holds the clone. Each step runs the board reconcile on the test GitHost
  # (test/support/adapters/git_host/fake.ex) with the real Claude Code Engineer and its stand-ins
  # (test/support/claude_code_test_setup.ex). The stand-in claude looks for trust up to the git root of its folder, as
  # Claude Code 2.1.302 does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-27.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    {:ok, TestSetup.setup(tmp)}
  end

  # Scenario: A new Engineer starts with no trust dialog

  defgiven ~r/^the Engineer folder that Claude Code does not trust yet\z/, _, %{
    card_settings: settings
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

  # Scenario: A trusted Engineer folder does not cover a clone

  defgiven ~r/^a Claude Code settings file that trusts the Engineer folder, and not the clone of the Card\z/,
           _,
           %{card_settings: settings, home: folder} do
    # The entry that conductor#27 wrote: the Engineer folder, which is above the git root of each clone.
    TestSetup.write_home(
      settings,
      ~s({"hasSeenAutoModeOutsideReadPrompt": true, "projects": {"#{folder}": {"hasTrustDialogAccepted": true}}}\n)
    )

    :ok
  end

  defthen ~r/^the settings file trusts the clone of the Card\z/, _, %{
    card_settings: settings,
    home: home,
    clone: clone
  } do
    assert trusted(settings) == Enum.sort([home, clone])
  end

  # Scenario: Each new Card adds one trust entry

  defgiven ~r/^an Engineer that runs for one Card\z/, _, %{card: card, homes: homes} do
    drag_into_build(card)
    {:ok, %{before: trusted_all(homes)}}
  end

  defwhen ~r/^the Owner drags a second Card into Build\z/, _, _ctx do
    second = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(second)
    drag_into_build(second)
    {:ok, %{second: second}}
  end

  defthen ~r/^its Engineer starts with no trust dialog\z/, _, %{second: second, screen: screen} do
    assert_at_work(screen_of(screen, second), second)
  end

  defthen ~r/^the settings file has one more entry, the clone of the second Card\z/, _, %{
    homes: homes,
    before: before,
    second: second
  } do
    home = Path.join(homes, "card-" <> String.replace(second, "#", "-"))
    assert trusted_all(homes) -- before == [clone(home, second)]
    assert length(trusted_all(homes)) == length(before) + 1
  end

  # Scenario: A restart of the same Card changes no Claude Code setting

  defgiven ~r/^an Engineer that ran for a Card, and its clone that Claude Code trusts\z/, _, %{
    card: card,
    card_settings: settings,
    clone: clone,
    sessions: sessions
  } do
    drag_into_build(card)
    assert clone in trusted(settings)
    # The Engineer's session ended: the stand-in tmux no longer knows it.
    File.write!(sessions, "")
    {:ok, %{before: File.read!(settings)}}
  end

  defwhen ~r/^Conductor starts the Engineer of the same Card again\z/, _, %{
    card: card,
    screen: screen
  } do
    File.rm!(screen)
    assert AISession.start(card, [], nil) == :ok
    :ok
  end

  defthen ~r/^its Engineer starts with no trust dialog, and Conductor changes no Claude Code setting\z/,
          _,
          %{
            card: card,
            screen: screen,
            card_settings: settings,
            before: before
          } do
    assert_at_work(screen, card)
    assert File.read!(settings) == before
  end

  # Scenario: Conductor keeps every other Claude Code setting

  defgiven ~r/^a Claude Code settings file with other projects, MCP servers and a login\z/, _, %{
    card_settings: settings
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

    TestSetup.write_home(settings, Jason.encode!(values))
    {:ok, %{values: values}}
  end

  defwhen ~r/^Conductor starts an Engineer\z/, _, %{card: card} do
    assert AISession.start(card, [], nil) == :ok
    :ok
  end

  defthen ~r/^the file holds the same values as before, plus the trust of the Engineer's clone\z/,
          _,
          %{
            card_settings: settings,
            values: values,
            clone: clone
          } do
    expected =
      values
      |> put_in(["projects", clone], %{"hasTrustDialogAccepted" => true})
      |> Map.put("hasSeenAutoModeOutsideReadPrompt", true)
      # The decline of the offer "Teach auto mode about your environment?" (conductor#96).
      |> Map.put("autoModeEnvSetup", %{"dismissed" => true})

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

  # The folders that the settings files of all the Card users trust, sorted.
  defp trusted_all(homes) do
    homes
    |> Path.join("*/.claude.json")
    |> Path.wildcard(match_dot: true)
    |> Enum.flat_map(&trusted/1)
    |> Enum.sort()
  end

  # The folders that the settings file trusts, sorted.
  defp trusted(settings) do
    settings
    |> File.read!()
    |> Jason.decode!()
    |> Map.get("projects", %{})
    |> Enum.filter(fn {_dir, project} -> project["hasTrustDialogAccepted"] == true end)
    |> Enum.map(fn {dir, _project} -> dir end)
    |> Enum.sort()
  end

  defp clone(folder, card) do
    [repo, number] = String.split(card, "#")
    Path.join(folder, "#{repo}-#{number}")
  end

  defp screen_of(screen, card) do
    [repo, number] = String.split(card, "#")
    Path.join(Path.dirname(screen), "card-#{repo}-#{number}")
  end
end
