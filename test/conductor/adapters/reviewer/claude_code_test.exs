defmodule Conductor.Adapters.Reviewer.ClaudeCodeTest do
  @moduledoc """
  The Claude Code Reviewer runs one bounded call of `claude` (dendral/conductor#165): one turn, no tools, no saved
  session, the prompt as a file, and a time limit. Integration level: it runs a real process, the stand-in for `claude`
  in test/fixtures/reviewer/claude, which reports what it got.
  """

  # Not async: the tests change the app's config of the Reviewer and the environment of the stand-in.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Reviewer.ClaudeCode

  setup do
    saved = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.put(saved, :claude, Path.expand("test/fixtures/reviewer/claude"))
    )

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, saved)
      System.delete_env("FAKE_REVIEW_SLEEP")
      System.delete_env("FAKE_REVIEW_IGNORE_TERM")
      System.delete_env("FAKE_REVIEW_ANSWER")
    end)

    :ok
  end

  test "runs one turn with no tools and no saved session, with the prompt as a file in a folder it removes after" do
    prompt = String.duplicate("A long diff line.\n", 20_000)

    assert {:ok, %{text: text, model: "claude-test-model"}} =
             ClaudeCode.review("conductor#165", prompt, "Review it now.")

    got = JSON.decode!(text)

    assert ["-p", "--max-turns", "1", "--tools", "", "--no-session-persistence" | _rest] =
             got["args"]

    assert Enum.take(got["args"], -1) == ["Review it now."]
    assert "--output-format" in got["args"] and "json" in got["args"]
    refute "--model" in got["args"]
    # The prompt went in whole, through the file, though it is longer than one argument may be.
    assert got["prompt"] == prompt
    refute File.exists?(got["cwd"])
  end

  test "names the model of the config when it has one" do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :model, "opus"))

    assert {:ok, %{text: text}} = ClaudeCode.review("conductor#165", "prompt", "ask")
    assert ["--model", "opus", "ask"] = Enum.take(JSON.decode!(text)["args"], -3)
  end

  test "a call that runs out of time gives an error, and the call ends" do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :timeout_secs, 1))
    System.put_env("FAKE_REVIEW_SLEEP", "30")

    {micros, result} = :timer.tc(fn -> ClaudeCode.review("conductor#165", "prompt", "ask") end)
    assert result == {:error, :timeout}
    assert micros < 15_000_000
  end

  test "a call that `timeout` must KILL after its grace time (exit 137) also gives a timeout" do
    # The stand-in is an Elixir script: its VM must start and ignore TERM before `timeout` sends TERM. On a loaded CI
    # runner the VM can take more than 1 s to start, and then TERM ends the call (exit 124), so the limit is 5 s. A call
    # that TERM ends still takes about 5 s, under the 10 s that the test asserts.
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :timeout_secs, 5))
    System.put_env("FAKE_REVIEW_SLEEP", "30")
    System.put_env("FAKE_REVIEW_IGNORE_TERM", "1")

    {micros, result} = :timer.tc(fn -> ClaudeCode.review("conductor#416", "prompt", "ask") end)
    assert result == {:error, :timeout}
    # The 10 seconds of `--kill-after` passed, so KILL ended the call, not TERM.
    assert micros > 10_000_000
  end

  test "a call that exits with an error gives its exit code and its output" do
    System.put_env("FAKE_REVIEW_ANSWER", "exit")

    assert ClaudeCode.review("conductor#165", "prompt", "ask") ==
             {:error, {:claude, 3, "claude: out of credits"}}
  end

  test "an answer that reports an error gives its subtype and its result" do
    System.put_env("FAKE_REVIEW_ANSWER", "is_error")

    assert ClaudeCode.review("conductor#165", "prompt", "ask") ==
             {:error, {:claude, "error_max_turns", "Too many turns"}}
  end

  test "an answer that is not JSON gives the start of the output" do
    System.put_env("FAKE_REVIEW_ANSWER", "not_json")

    assert ClaudeCode.review("conductor#165", "prompt", "ask") ==
             {:error, {:claude, :not_json, "not json\n"}}
  end

  test "an answer with no model usage names the model of the config, or the default" do
    System.put_env("FAKE_REVIEW_ANSWER", "no_usage")
    assert {:ok, %{model: "default"}} = ClaudeCode.review("conductor#165", "prompt", "ask")

    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :model, "opus"))
    assert {:ok, %{model: "opus"}} = ClaudeCode.review("conductor#165", "prompt", "ask")
  end
end
