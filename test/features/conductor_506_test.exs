defmodule Conductor.Features.Conductor506Test do
  # dendral/conductor#506: an Engineer's settings allow the push of its own branch, `engineer/<n>-...`, so Claude
  # Code's auto mode classifier does not refuse it, and they allow nothing more.
  #
  # The steps run the real hook: the ClaudeCode Adapter writes the settings of the Engineer's session, and the step runs
  # the PreToolUse hook command of those settings, as Claude Code runs it, with the hook input on stdin. The hook calls
  # a real server of the Endpoint on a free port (test/support/hook_server.ex). The step reads the allow and deny
  # patterns of the settings as Claude Code matches them: `*` matches any text, a deny pattern wins over an allow
  # pattern, and an allow pattern covers a chained line only when it covers each simple command of the line.
  # CI lacks the real Claude Code and its classifier: the smoke test of the Card's Definition of Done checks them on the
  # next Card in Build after the deploy. Gitea's branch protection of master runs on the server, out of reach of CI.
  # The scenarios name conductor#495; each step puts the number of the test's own Card in its place.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-506.feature"
  import Conductor.Test.APIRequests, only: [card_in: 1]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Test.HookServer

  import Conductor.Test.ClaudeCodePatterns

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    tmp = Path.join(System.tmp_dir!(), "conductor-506-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    config = Application.fetch_env!(:conductor, ClaudeCode)

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, config)
      File.rm_rf!(tmp)
    end)

    server = start_supervised!(HookServer)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config,
        folder: Path.join(tmp, "engineers"),
        api_urls: [HookServer.url(server)]
      )
    )

    {:ok, %{homes: TestSetup.card_users(tmp)}}
  end

  defgiven ~r/^(the Engineer of conductor#495 in auto mode|the same Engineer)\z/, _, %{
    homes: homes
  } do
    card = card_in("Build")
    home = TestSetup.card_home(homes, card)
    :ok = ClaudeCode.write_settings(card, [], [])
    dir = Path.join(home, String.replace(card, "#", "-"))
    File.mkdir_p!(dir)
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    [_repo, number] = String.split(card, "#")
    {:ok, %{engineer: %{settings: settings, dir: dir}, number: number}}
  end

  defwhen ~r/^it runs (?<command>git push .+)\z/,
          %{command: command},
          %{engineer: engineer, number: number} do
    line = String.replace(command, "495", number)
    call = %{"tool_name" => "Bash", "tool_input" => %{"command" => line}}
    {:ok, %{command_line: line, hook: HookServer.run_hook(engineer, call)}}
  end

  defthen ~r/^the push runs with no refusal and no prompt\z/,
          _,
          %{command_line: line, hook: hook, engineer: engineer} do
    # Conductor's tool policy gives no decision, so the settings decide: an allow pattern covers the push and no deny
    # pattern names it, so Claude Code runs it with no prompt and asks no classifier.
    assert hook == {"", 0}
    assert covers?(allow(engineer), line)
    refute Enum.any?(deny(engineer), &matches?(&1, line))
  end

  defthen ~r/^Claude Code checks the second command as before, and the allow rule does not cover it\z/,
          _,
          %{command_line: line, hook: hook, engineer: engineer} do
    assert hook == {"", 0}
    [push, curl] = simple_commands(line)
    assert covers?(allow(engineer), push)
    refute covers?(allow(engineer), curl)
    refute covers?(allow(engineer), line)
  end

  defthen ~r/^Conductor's policy refuses it, and Gitea's branch protection refuses it on the server\z/,
          _,
          %{command_line: line, hook: {out, 0}, engineer: engineer} do
    assert %{"hookSpecificOutput" => %{"permissionDecision" => "deny"}} = Jason.decode!(out)

    # The allow pattern of the branch prefix matches this line too, but Claude Code's deny pattern wins over it.
    assert Enum.any?(deny(engineer), &matches?(&1, line))
  end

  defp allow(engineer), do: engineer.settings["permissions"]["allow"]
  defp deny(engineer), do: engineer.settings["permissions"]["deny"]
end
