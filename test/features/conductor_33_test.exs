defmodule Conductor.Features.Conductor33Test do
  # dendral/conductor#33: an Engineer that fails twice gets a Fresh Start. When CI fails on a second commit of a Card's
  # pull request, Conductor clears the Engineer's session and gives it its first prompt again.
  # Each step runs the real reconcile, the real Commands and the real Claude Code Engineer with its stand-ins
  # (test/support/claude_code_test_setup.ex). The stand-in tmux records each call, so a Then reads the keys that
  # Conductor typed into the Engineer's session from its log.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-33.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    {:ok, TestSetup.setup(tmp)}
  end

  # Scenario: CI fails once

  defgiven ~r/^a Card's pull request whose CI passed or never ran\z/, _, %{card: card} do
    open_pull_request(card)
    :ok
  end

  defwhen ~r/^CI fails on the pull request's newest commit\z/, _, %{card: card} do
    Fake.ci_failed(card)
    reconcile()
  end

  # Since conductor#66 the Engineer gets the prompt of a red CI here, but no Escape and no /clear.
  defthen ~r/^Conductor does not clear the Engineer's session\z/, _, %{tmux_log: log} do
    refute Enum.any?(keys(log), &(&1 =~ ~r/ (Escape|-l \/clear)\z/))
    :ok
  end

  # Scenario: CI fails a second time

  defgiven ~r/^CI failed on one commit of a Card's pull request\z/, _, %{card: card} do
    open_pull_request(card)
    fail_once(card)
    :ok
  end

  defwhen ~r/^CI fails on a newer commit of the same pull request\z/, _, %{
    card: card,
    clone: clone
  } do
    fail_on_newer_commit(card, clone)
    :ok
  end

  defthen ~r/^Conductor clears the Engineer's session and gives it its first prompt again\z/,
          _,
          %{card: card, tmux_log: log} do
    # The keys before the Fresh Start are the prompt of the first red CI (conductor#66).
    assert [stop, clear, enter, prompt, enter_again] = Enum.take(keys(log), -5)
    session = session(card)

    # The Fresh Start waits for the end of the Engineer's turn (conductor#274); Escape empties the input line, so
    # /clear reaches an empty one.
    assert stop == "send-keys -t =#{session}: Escape"
    assert clear == "send-keys -t =#{session}: -l /clear"
    assert enter == "send-keys -t =#{session}: Enter"
    assert prompt =~ "send-keys -t =#{session}: -l You are the Engineer of Card #{card}."
    assert enter_again == "send-keys -t =#{session}: Enter"
    :ok
  end

  # Scenario: The Engineer goes on from its own work

  defgiven ~r/^an Engineer whose session Conductor cleared\z/,
           _,
           %{card: card, clone: clone, tmux_log: log} do
    open_pull_request(card)
    fail_once(card)
    fail_on_newer_commit(card, clone)
    assert "send-keys -t =#{session(card)}: -l /clear" in keys(log)
    :ok
  end

  defwhen ~r/^the Engineer reads its first prompt\z/, _, %{card: card, tmux_log: log} do
    prefix = "send-keys -t =#{session(card)}: -l You are"
    [prompt] = for key <- keys(log), String.starts_with?(key, prefix), do: key
    {:ok, %{prompt: prompt}}
  end

  defthen ~r/^the prompt tells it to read AGENTS.md and the Card before the code, and to judge the work of its branch and pull request against the Card\z/,
          _,
          %{card: card, prompt: prompt} do
    [_repo, number] = String.split(card, "#")
    assert prompt =~ "branch */#{number}-*"
    assert prompt =~ "pull request whose body says `Closes ##{number}`"
    assert prompt =~ "First read AGENTS.md, then the Card in full"
    assert prompt =~ "Only then look at the code."
    assert prompt =~ "Judge that work against the Card"
    refute prompt =~ "start from"
    :ok
  end

  # The Owner drags the Card into Build, so Conductor starts its Engineer; the Engineer opens the pull request.
  defp open_pull_request(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    reconcile()
  end

  defp fail_once(card) do
    Fake.ci_failed(card)
    reconcile()
  end

  # The Engineer pushes a newer commit; the reconcile reads it while CI runs, then reads its failure.
  defp fail_on_newer_commit(card, clone) do
    Fake.push(card, "commit-2")
    reconcile()
    Fake.ci_failed(card)
    between_turns(clone)
    reconcile()
  end

  # The Engineer ends its turn: its Stop hook writes the state line, so the Fresh Start types (conductor#274).
  defp between_turns(clone),
    do:
      File.write!(
        clone <> ".state",
        ~s({"at":#{System.os_time(:second)},"hook":"Stop","input":{}}\n)
      )

  # The keys that Conductor typed into a session: each send-keys call of the stand-in tmux log.
  defp keys(log) do
    log
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.filter(&String.starts_with?(&1, "send-keys"))
  end

  defp session(card), do: "card-" <> String.replace(card, "#", "-")
end
