defmodule Conductor.Features.Conductor223Test do
  # dendral/conductor#223: each Engineer session starts with Claude Code's prompt suggestions turned off, so its input
  # box holds no suggested prompt that a stray Enter sends. Each step runs the board reconcile on the test GitHost with
  # the real Claude Code Engineer and its stand-ins (test/support/claude_code_test_setup.ex). The stand-in claude shows
  # its input box after its turn, with a suggested prompt unless the session's local settings turn suggestions off, as
  # Claude Code 2.1.316 does.
  # The end-to-end check of the second scenario runs the real Claude Code, which CI lacks:
  # test/conductor/adapters/engineer/claude_code_prompt_suggestions_test.exs (`mix test --only real_claude`) starts
  # Engineers with ClaudeCode.start/2 in tmux and reads the input box with `tmux capture-pane` after a turn. It also
  # proves that promptSuggestionEnabled is the real key.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-223.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.Engineer.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    {:ok, TestSetup.setup(tmp)}
  end

  # Scenario: The Engineer settings turn prompt suggestions off

  defgiven ~r/^a Card in Build\z/, _, %{card: card} do
    Fake.move(card, "Build")
    :ok
  end

  defwhen ~r/^Conductor writes the Engineer's settings and starts the Engineer\z/, _, %{
    card: card
  } do
    drag_into_build(card)
  end

  defthen ~r/^the settings turn prompt suggestions off\z/, _, %{folder: folder, card: card} do
    assert local_settings(folder, card)["promptSuggestionEnabled"] == false
  end

  # Scenario: The input box is empty after a turn

  defgiven ~r/^an Engineer session that Conductor started\z/, _, %{card: card} do
    drag_into_build(card)
  end

  # The fake tmux runs the fake claude to the end of its turn before new-session returns, so the screen is final.
  defwhen ~r/^the Engineer's turn ends\z/, _, %{screen: screen, card: card} do
    shown = File.read!(screen)
    assert shown =~ "Working on: You are the Engineer of Card #{card}."
    {:ok, %{shown: shown}}
  end

  defthen ~r/^the input box holds no suggested text\z/, _, %{shown: shown} do
    assert shown |> String.split("\n", trim: true) |> List.last() == "❯"
  end

  defp local_settings(folder, card) do
    [repo, number] = String.split(card, "#")

    folder
    |> Path.join("#{repo}-#{number}/.claude/settings.local.json")
    |> File.read!()
    |> Jason.decode!()
  end
end
