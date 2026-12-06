defmodule Conductor.Adapters.AISession.FakeClaudeTest do
  @moduledoc """
  The stand-in claude (test/fixtures/shell/claude) copies the trust rule of Claude Code 2.1.302: it looks for trust from
  its folder up to the git root of that folder, and stops there (conductor#42). It also copies the gate of the offer
  "Teach auto mode about your environment?" of Claude Code 2.1.316 (conductor#96).
  """

  use ExUnit.Case, async: true

  @moduletag :tmp_dir

  test "trust on the parent of a git root does not count, and trust on the git root does", %{
    tmp_dir: tmp
  } do
    clone = Path.join(tmp, "conductor-1")
    File.mkdir_p!(Path.join(clone, ".git"))
    settings = Path.join(tmp, ".claude.json")

    File.write!(settings, trust(tmp))
    assert run(clone, settings) =~ "Do you trust the files in this folder?"

    File.write!(settings, trust(clone))
    assert run(clone, settings) =~ "Working on: the prompt"
  end

  # Claude Code 2.1.316 offers the scan once auto mode blocked 5 tool calls, unless "Don't show again" (`dismissed`)
  # or "Not now" in the last 7 days (`dismissedAt`, in milliseconds) declined it (conductor#96).
  for {name, setup, offer?} <- [
        {"4 blocks", %{"denials" => 4}, false},
        {"5 blocks", %{"denials" => 5}, true},
        {"5 blocks and \"Don't show again\"", %{"denials" => 5, "dismissed" => true}, false},
        {"5 blocks and \"Not now\" 1 day ago", %{"denials" => 5, "dismissedAt" => :day}, false},
        {"5 blocks and \"Not now\" 8 days ago",
         %{"denials" => 5, "dismissedAt" => :week_and_a_day}, true}
      ] do
    test "with #{name}, the stand-in offers the scan of the environment: #{offer?}", %{
      tmp_dir: tmp
    } do
      settings = Path.join(tmp, ".claude.json")
      File.write!(settings, trust(tmp, dismissed_at(unquote(Macro.escape(setup)))))

      assert run(tmp, settings) =~ "Teach auto mode about your environment?" == unquote(offer?)
    end
  end

  defp dismissed_at(%{"dismissedAt" => ago} = setup) do
    days = %{day: 1, week_and_a_day: 8}
    Map.put(setup, "dismissedAt", System.os_time(:millisecond) - days[ago] * 86_400_000)
  end

  defp dismissed_at(setup), do: setup

  defp trust(dir, setup \\ %{}),
    do:
      Jason.encode!(%{
        "hasSeenAutoModeOutsideReadPrompt" => true,
        "autoModeEnvSetup" => setup,
        "projects" => %{dir => %{"hasTrustDialogAccepted" => true}}
      })

  defp run(dir, settings) do
    {out, 0} =
      System.cmd(Path.expand("test/fixtures/shell/claude"), ["the prompt"],
        cd: dir,
        env: [{"HOME", Path.dirname(settings)}]
      )

    out
  end
end
