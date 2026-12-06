defmodule Conductor.Features.Conductor44Test do
  # dendral/conductor#44: each Engineer shows in the Owner's sidebar, because Conductor starts it with Remote Control.
  # Each step runs the real Claude Code Engineer and its stand-ins (test/support/claude_code_test_setup.ex). The stand-in
  # tmux records each call, so a Then reads the claude command from its log.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-44.feature"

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

  # Scenario: A new Engineer starts with Remote Control

  defgiven ~r/^a Card with no clone and no session\z/, _, %{card: card, folder: folder} do
    refute File.exists?(folder)
    refute AISession.running?(card)
    :ok
  end

  defwhen ~r/^the Owner drags the Card into Build\z/, _, %{card: card} do
    drag_into_build(card)
  end

  defthen ~r/^Conductor starts claude with the name card-<repo>-<n> and Remote Control named card-<repo>-<n>\z/,
          _,
          %{card: card, tmux_log: log} do
    assert File.read!(log) =~ claude_command(card)
    :ok
  end

  defthen ~r/^the Card is the first prompt, as before\z/, _, %{card: card, screen: screen} do
    assert File.read!(screen) =~ "Working on: You are the Engineer of Card #{card}."
    :ok
  end

  # Scenario: An Engineer started again starts with Remote Control too

  defgiven ~r/^a Card whose clone exists and whose session stopped\z/, _, %{
    card: card,
    origin: origin,
    folder: folder
  } do
    dir = Path.join(folder, String.replace(card, "#", "-"))
    {_out, 0} = System.cmd("git", ["clone", "--quiet", Path.join(origin, "conductor.git"), dir])
    File.write!(Path.join(dir, "work.txt"), "unpushed work")
    refute AISession.running?(card)
    {:ok, %{dir: dir}}
  end

  defwhen ~r/^Conductor starts the Engineer of the Card again\z/, _, %{card: card} do
    assert AISession.start(card, [], nil) == :ok
    :ok
  end

  defthen ~r/^Conductor starts claude with the same name and Remote Control, and clones nothing\z/,
          _,
          %{card: card, dir: dir, tmux_log: log} do
    assert File.read!(log) =~ claude_command(card)
    assert File.read!(Path.join(dir, "work.txt")) == "unpushed work"
    # A clone into a folder that is not empty fails, so a start of :ok ran no clone.
    :ok
  end

  # The stand-in tmux logs its arguments joined by spaces.
  # The command of claude, with the hooks file of conductor#53 between the flags and the first prompt.
  defp claude_command(card) do
    session = "card-" <> String.replace(card, "#", "-")
    flags = Regex.escape("claude --name #{session} --remote-control #{session} --settings ")

    Regex.compile!(
      flags <> "\\S+\\.settings\\.json " <> Regex.escape("You are the Engineer of Card #{card}.")
    )
  end
end
