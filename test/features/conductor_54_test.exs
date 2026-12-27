defmodule Conductor.Features.Conductor54Test do
  # dendral/conductor#54: Conductor posts each Check it ran on a Card's pull request as one commit status, and the build
  # fails on a retired word. The first three scenarios drive the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex); the last two run the word check of CI
  # (scripts/check-retired-words.exs), on a folder of the test and on this clone.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-54.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Inputs.Sensors
  alias Conductor.ShellScripts
  alias Conductor.StateKeeperReads

  @moduletag :tmp_dir

  @list "priv/retired_words.txt"
  @script Path.expand("scripts/check-retired-words.exs")

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(Conductor.FakeAISession)
    :ok
  end

  # Scenario: Conductor posts each Check that it ran as one commit status

  defgiven ~r/^a Card in Build whose pull request is open and whose CI has not passed\z/, _, _ do
    {:ok, %{card: red_card()}}
  end

  defwhen ~r/^the StateKeeper walks the Card\z/, _, %{card: card} do
    tick(card)
  end

  defthen ~r/^the pull request's newest commit has the status "conductor\/PullRequestOpen" with the state success\z/,
          _,
          %{card: card} do
    assert Twin.statuses(card)["conductor/PullRequestOpen"] == "success"
  end

  defthen ~r/^it has the status "conductor\/CIGreen" with the state failure\z/, _, %{card: card} do
    assert Twin.statuses(card)["conductor/CIGreen"] == "failure"
  end

  # Scenario: Conductor's own statuses do not change CIGreen

  defgiven ~r/^a pull request whose CI passed and that has the status "conductor\/CIGreen" failure from an earlier walk\z/,
           _,
           _ do
    card = red_card()
    tick(card)
    assert Twin.statuses(card)["conductor/CIGreen"] == "failure"
    Twin.ci(card, "success")
    {:ok, %{card: card}}
  end

  defthen ~r/^CIGreen gives Pass and Conductor posts "conductor\/CIGreen" success\z/,
          _,
          %{card: card} do
    assert %{result: :pass} = StateKeeperReads.results(card)[CIGreen]
    assert Twin.statuses(card)["conductor/CIGreen"] == "success"
  end

  # Scenario: A result that did not change is not posted again

  defgiven ~r/^a Card whose Checks Conductor posted for its newest commit\z/, _, _ do
    card = red_card()
    tick(card)
    posts = Twin.status_posts(card)
    assert posts > 0
    {:ok, %{card: card, posts: posts}}
  end

  defwhen ~r/^the StateKeeper walks the Card 10 more times with the same Facts\z/,
          _,
          %{card: card} do
    for _walk <- 1..10, do: tick(card)
    :ok
  end

  defthen ~r/^Conductor posts no new status\z/, _, %{card: card, posts: posts} do
    assert Twin.status_posts(card) == posts
  end

  # Scenario: A retired word fails the build

  # The word comes from the Story, so this file names no retired word; the list of this clone holds it.
  defgiven ~r/^a guide that holds the word "(?<word>\w+)"\z/, %{word: word}, %{tmp_dir: tmp} do
    assert @list |> File.read!() |> String.contains?("\n#{word}, Check\n")
    {_out, 0} = System.cmd("git", ["init", "--quiet", tmp])
    ShellScripts.write!(tmp, @list, "#{word}, Check\n")
    ShellScripts.write!(tmp, "guides/a-guide.md", "# A guide\n\nEach #{word} reads Facts.\n")
    {:ok, %{dir: tmp, word: word}}
  end

  defwhen ~r/^the word check runs\z/, _, %{dir: dir} do
    {:ok, %{result: word_check(dir)}}
  end

  defthen ~r/^it fails and names the file, the line, the word and the word that replaces it\z/,
          _,
          %{result: result, word: word} do
    assert {output, 1} = result
    assert output =~ "guides/a-guide.md:3: #{word} -> Check"
  end

  # Scenario: Master holds no retired word

  defgiven ~r/^the conductor repo after this Card\z/, _, _ do
    {:ok, %{dir: File.cwd!()}}
  end

  defwhen ~r/^the word check runs on lib, guides, docs, priv, test, config and ROADMAP.md\z/,
          _,
          %{dir: dir} do
    {:ok, %{result: word_check(dir)}}
  end

  defthen ~r/^it passes\z/, _, %{result: result} do
    # The second line is of the other part of the script (conductor#787).
    assert result ==
             {"no retired word in lib, guides, docs, priv, test, config, ROADMAP.md\n" <>
                "no data acts in guides, AGENTS.md, priv/prompts\n", 0}
  end

  # The word check as CI runs it: plain elixir, on the git work tree `dir`.
  defp word_check(dir), do: System.cmd("elixir", [@script, dir], stderr_to_stdout: true)

  # A Card of its own repository in Build, with an open pull request whose CI ended red. The StateKeeper keeps the
  # Cards of every test by name.
  defp red_card do
    card = Twin.add_card("checks-#{System.unique_integer([:positive])}")
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/conductor.ex"])
    Twin.ci(card, "failure")
    card
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
    :ok
  end
end
