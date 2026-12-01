defmodule Conductor.Adapters.Engineer.FakeClaudeTest do
  @moduledoc """
  The stand-in claude (test/fixtures/shell/claude) copies the trust rule of Claude Code 2.1.302: it looks for trust from
  its folder up to the git root of that folder, and stops there (conductor#42).
  """

  use ExUnit.Case, async: true

  @moduletag :tmp_dir

  test "trust on the parent of a git root does not count, and trust on the git root does", %{
    tmp_dir: tmp
  } do
    clone = Path.join(tmp, "conductor-1")
    File.mkdir_p!(Path.join(clone, ".git"))
    settings = Path.join(tmp, "claude.json")

    File.write!(settings, trust(tmp))
    assert run(clone, settings) =~ "Do you trust the files in this folder?"

    File.write!(settings, trust(clone))
    assert run(clone, settings) =~ "Working on: the prompt"
  end

  defp trust(dir),
    do:
      Jason.encode!(%{
        "hasSeenAutoModeOutsideReadPrompt" => true,
        "projects" => %{dir => %{"hasTrustDialogAccepted" => true}}
      })

  defp run(dir, settings) do
    {out, 0} =
      System.cmd(Path.expand("test/fixtures/shell/claude"), ["the prompt"],
        cd: dir,
        env: [{"FAKE_CLAUDE_SETTINGS", settings}]
      )

    out
  end
end
