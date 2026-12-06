defmodule Conductor.Features.Conductor225Test do
  # dendral/conductor#225: the tool policy refuses a long command that the TechLead runs in the foreground, and its
  # `use` line names the background form, so the TechLead never blocks and the Owner always gets an answer.
  #
  # Each step runs the real hook of the TechLead's session: the ClaudeCode Adapter writes the settings of the session,
  # and the step runs the PreToolUse hook command of those settings, as Claude Code runs it, with the hook input on
  # stdin. The hook calls a real server of the Endpoint on a free port (test/support/hook_server.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config and write the TechLead's token file.
  use Cabbage.Feature, async: false, file: "conductor-225.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Authorizer
  alias Conductor.Scope
  alias Conductor.Test.HookServer
  alias Conductor.Tokens

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    tmp = Path.join(System.tmp_dir!(), "conductor-225-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    token_file = Tokens.file("tech-lead")
    token = File.read(token_file)

    on_exit(fn ->
      Application.put_env(:conductor, ClaudeCode, config)
      File.rm_rf!(tmp)

      case token do
        {:ok, old} -> File.write!(token_file, old)
        {:error, _} -> File.rm(token_file)
      end
    end)

    server = start_supervised!(HookServer)
    folder = Path.join(tmp, "engineers")

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config, folder: folder, api_urls: [HookServer.url(server)])
    )

    {:ok, %{folder: folder}}
  end

  defgiven ~r/^the TechLead session\z/, _, %{folder: folder} do
    :ok = Tokens.write_tech_lead()
    :ok = ClaudeCode.write_settings(Scope.tech_lead_account(), [], [])
    dir = Path.join(folder, "tech-lead")
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()
    {:ok, %{session: %{dir: dir, settings: settings}}}
  end

  defwhen ~r/^the TechLead runs make start in the (?<how>foreground|background)\z/,
          %{how: how},
          %{session: session} do
    input = %{"command" => "make start", "run_in_background" => how == "background"}
    {:ok, %{hook: HookServer.run_hook(session, %{"tool_name" => "Bash", "tool_input" => input})}}
  end

  defthen ~r/^the tool policy refuses it, and its use line says to run it in the background\z/,
          _,
          %{hook: {out, status}} do
    assert status == 0

    # Claude Code runs no command that its PreToolUse hook denies, and shows the reason to the session.
    assert %{
             "hookSpecificOutput" => %{
               "permissionDecision" => "deny",
               "permissionDecisionReason" => reason
             }
           } = Jason.decode!(out)

    rule = Enum.find(Authorizer.deny_rules(:tech_lead), &(&1.id == :long_command_in_foreground))
    assert reason == rule.use
    assert reason =~ "run_in_background: true"
  end

  defthen ~r/^the tool policy allows it\z/, _, %{hook: hook} do
    # The hook gives no decision, so Claude Code runs the command.
    assert hook == {"", 0}
  end
end
