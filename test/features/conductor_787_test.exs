defmodule Conductor.Features.Conductor787Test do
  # dendral/conductor#787: CI refuses a guide or a prompt in which data acts. Each scenario runs the command of the step
  # "Word check" of .gitea/workflows/pr-qa.yml: on a folder of the test, and on this clone.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-787.feature"

  alias Conductor.ShellScripts

  @moduletag :tmp_dir

  @workflow ".gitea/workflows/pr-qa.yml"
  @script "scripts/check-retired-words.exs"

  # Scenario: An Engineer adds a wrong sentence

  defgiven ~r/^a pull request that adds "(?<sentence>[^"]+)" to a guide\z/,
           %{sentence: sentence},
           %{tmp_dir: tmp} do
    {_out, 0} = System.cmd("git", ["init", "--quiet", tmp])
    ShellScripts.write!(tmp, "guides/a-guide.md", "# A guide\n\n#{sentence}\n")
    {:ok, %{dir: tmp}}
  end

  defwhen ~r/^CI checks the pull request\z/, _, %{dir: dir} do
    {:ok, %{result: word_check(dir)}}
  end

  defthen ~r/^CI is red\z/, _, %{result: result} do
    assert {_log, 1} = result
    :ok
  end

  defthen ~r/^the log names the file, the line, and the words "(?<words>[^"]+)"\z/,
          %{words: words},
          %{result: {log, _code}} do
    assert log =~ ~r/^guides\/a-guide\.md:3: .*#{words}/m
    :ok
  end

  # Scenario: The guides are right

  defgiven ~r/^the guides and the prompts of master after this Card\z/, _, _ do
    {:ok, %{dir: File.cwd!()}}
  end

  defwhen ~r/^CI checks them\z/, _, %{dir: dir} do
    {:ok, %{result: word_check(dir)}}
  end

  defthen ~r/^CI finds no sentence in which data acts\z/, _, %{result: {log, code}} do
    assert code == 0, log
    assert log =~ "no data acts in guides, AGENTS.md, priv/prompts"
    :ok
  end

  # The step "Word check" as CI runs it, on the git work tree `dir`.
  defp word_check(dir) do
    assert File.read!(@workflow) =~ "run: elixir #{@script}\n"
    System.cmd("elixir", [Path.expand(@script), dir], stderr_to_stdout: true)
  end
end
