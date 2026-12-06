defmodule Conductor.Features.Conductor226Test do
  # dendral/conductor#226: a reply or a tool output that holds a secret pattern or a session path never reaches the
  # Owner. The Stop hook refuses such a reply, and the PostToolUse hook tells the session not to show such an output.
  #
  # The steps run the real hooks: the ClaudeCode Adapter writes the settings of the TechLead's session, and each step
  # runs the hook command of those settings, as Claude Code runs it, with the hook input on stdin. The hook calls a real
  # server of the Endpoint on a free port (test/support/hook_server.ex). The end-to-end check with a real TechLead
  # session is test/conductor/adapters/ai_session/claude_code_reply_scan_test.exs (`mix test --only real_claude`).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config.
  use Cabbage.Feature, async: false, file: "conductor-226.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Scope
  alias Conductor.Test.HookServer

  # A fake token, in the form of a secret name and its value.
  @secret "fa4e70k3n9d2"
  @reply "Done. The bot uses GITEA_TOKEN=#{@secret} now."

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    tmp = Path.join(System.tmp_dir!(), "conductor-226-#{System.unique_integer([:positive])}")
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

    :ok = Conductor.Tokens.write_tech_lead()
    :ok = ClaudeCode.write_settings(Scope.tech_lead_account(), [], [])
    dir = Path.join([tmp, "engineers", "tech-lead"])
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    {:ok, %{tech_lead: %{settings: settings, dir: dir}}}
  end

  defgiven ~r/^a TechLead reply that holds a string that matches a secret pattern\z/, _, _state do
    {:ok, %{reply: @reply}}
  end

  defwhen ~r/^the session ends its turn\z/, _, %{tech_lead: tech_lead, reply: reply} do
    # The hook input of Claude Code's Stop hook at the end of a turn.
    stop = %{
      "last_assistant_message" => reply,
      "stop_hook_active" => false,
      "cwd" => tech_lead.dir
    }

    {:ok, %{hook: HookServer.run_hook(tech_lead, stop, "Stop")}}
  end

  defthen ~r/^the Stop hook refuses the reply and names the pattern, not the value\z/, _, %{
    hook: {out, 0}
  } do
    assert %{"decision" => "block", "reason" => reason} = Jason.decode!(out)
    assert reason =~ "the value of a secret name"
    refute out =~ @secret
  end

  defgiven ~r/^a tool output that holds \/home\/dendral-session\z/, _, _state do
    # The session path of the tests: config/test.exs gives /home/dendral-session.
    [path] = Application.fetch_env!(:conductor, Conductor.Inputs.OutputScan)[:session_paths]
    assert path == "/home/dendral-session"
    {:ok, %{path: path, output: %{"stdout" => "#{path}/conductor/README.md\n", "stderr" => ""}}}
  end

  defwhen ~r/^the PostToolUse hook runs\z/, _, %{tech_lead: tech_lead, output: output} do
    # The hook input of Claude Code's PostToolUse hook after a Bash call.
    call = %{
      "tool_name" => "Bash",
      "tool_input" => %{"command" => "ls ~/conductor/README.md"},
      "tool_response" => output,
      "cwd" => tech_lead.dir
    }

    {:ok, %{hook: HookServer.run_hook(tech_lead, call, "PostToolUse")}}
  end

  defthen ~r/^the hook tells the session not to show that path to the Owner\z/, _, %{
    hook: {out, 0},
    path: path
  } do
    assert %{"decision" => "block", "reason" => reason} = Jason.decode!(out)
    assert reason =~ "a session path"
    assert reason =~ "Never show it to the Owner"
    # The answer names the pattern only.
    refute reason =~ path
  end
end
