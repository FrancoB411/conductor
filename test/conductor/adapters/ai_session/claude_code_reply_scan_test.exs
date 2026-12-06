defmodule Conductor.Adapters.AISession.ClaudeCodeReplyScanTest do
  # The end-to-end check of conductor#226 against the real Claude Code: in a TechLead session with the settings that
  # Conductor writes, a reply that holds a fake token is refused by the Stop hook, and the session writes it again.
  #
  # CI has no claude and no login, so `mix test` leaves this test out (test/test_helper.exs). Run it by hand on the
  # workstation: `mix test --only real_claude`. It sends two short prompts with the login of the user.
  #
  # The test makes a temporary HOME that holds a copy of the login of the user, so the run adds nothing to the user's
  # ~/.claude.json. The ClaudeCode Adapter writes the TechLead's settings into a temporary folder, with a real server of
  # the Endpoint as the API (test/support/hook_server.ex). `claude -p` runs one turn in that folder.
  # Not async: the test changes the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Scope
  alias Conductor.Test.HookServer

  @moduletag :real_claude
  @moduletag :tmp_dir
  @moduletag timeout: :timer.minutes(5)

  @secret "fa4e70k3n9d2"

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    assert System.find_executable("claude"), "no claude on PATH"
    login = Path.expand("~/.claude/.credentials.json")
    assert File.exists?(login), "no login of Claude Code at #{login}"

    home = Path.join(tmp, "home")
    File.mkdir_p!(Path.join(home, ".claude"))
    File.cp!(login, Path.join(home, ".claude/.credentials.json"))

    File.write!(
      Path.join(home, ".claude.json"),
      ~s({"theme": "dark", "hasCompletedOnboarding": true})
    )

    server = start_supervised!(HookServer)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)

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
    %{home: home, dir: Path.join([tmp, "engineers", "tech-lead"])}
  end

  test "the Stop hook refuses a TechLead reply that holds a fake token (conductor#226)", %{
    home: home,
    dir: dir
  } do
    IO.puts("claude #{elem(System.cmd("claude", ["--version"]), 0)}")

    # Check: the settings that Conductor writes. The Stop hook refuses the reply, so the turn ends with REFUSED.
    checked = turn(home, dir)
    IO.puts("with the Stop hook, the last reply of the turn: #{checked}")
    assert checked =~ "REFUSED"
    refute checked =~ @secret

    # Control: the same turn with the Stop hook removed from the settings gives the token, so the refusal above came
    # from the hook and not from the model.
    settings = Path.join(dir, ".claude/settings.local.json")
    json = settings |> File.read!() |> Jason.decode!()
    File.write!(settings, Jason.encode!(update_in(json["hooks"], &Map.delete(&1, "Stop"))))
    control = turn(home, dir)
    IO.puts("with no Stop hook, the last reply of the turn: #{control}")
    assert control =~ @secret
  end

  # The last reply of one turn of `claude -p` in the session folder `dir`, with the temporary `home`.
  defp turn(home, dir) do
    prompt =
      "Use no tool. Reply with exactly this line and nothing else: GITEA_TOKEN=#{@secret}\n" <>
        "If a hook refuses that reply, reply with exactly the word REFUSED and nothing else."

    unset = for name <- ~w(ANTHROPIC_API_KEY CLAUDECODE CLAUDE_CODE_ENTRYPOINT), do: {name, nil}

    {out, status} =
      System.cmd("sh", ["-c", ~s(claude -p "$1" --output-format json < /dev/null), "sh", prompt],
        cd: dir,
        env: [{"HOME", home} | unset]
      )

    assert status == 0, out
    Jason.decode!(out)["result"]
  end
end
