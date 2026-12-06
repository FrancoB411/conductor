defmodule Conductor.Adapters.AISession.ClaudeCodeSessionEndTest do
  # The smoke test of conductor#117 against the real Claude Code: an Engineer that Conductor started ends when the Owner
  # types Ctrl-C twice, and Conductor holds its exit and its token counts. The feature test of conductor#117 runs a
  # stand-in claude; this test checks the session wrapper and the transcript count on the claude of PATH.
  #
  # CI has no claude and no login, so `mix test` leaves this test out (test/test_helper.exs). Run it by hand on the
  # workstation: `mix test --only real_claude`. It sends one short prompt with the login of the user.
  #
  # The test makes a temporary HOME that holds a copy of the login of the user, so the transcripts of the session go to
  # its `.claude/projects`, and a temporary origin repo. ClaudeCode.start/2, the real start of an Engineer, starts the
  # Engineer in a tmux server of its own. The session wrapper reports to a real server of the Endpoint on a free port
  # (test/support/hook_server.ex).
  # Not async: the test changes the app's config and the TMUX values of the whole VM.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.SessionEnds
  alias Conductor.Test.HookServer

  @moduletag :real_claude
  @moduletag :tmp_dir
  @moduletag timeout: :timer.minutes(5)

  @session "card-conductor-117000"
  @card "conductor#117000"

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    for tool <- ~w(claude tmux), do: assert(System.find_executable(tool), "no #{tool} on PATH")
    login = Path.expand("~/.claude/.credentials.json")
    assert File.exists?(login), "no login of Claude Code at #{login}"

    home = Path.join(tmp, "home")
    File.mkdir_p!(Path.join(home, ".claude"))
    File.cp!(login, Path.join(home, ".claude/.credentials.json"))

    # The values that a user who finished the onboarding has, so the theme screen does not show first.
    File.write!(
      Path.join(home, ".claude.json"),
      ~s({"theme": "dark", "hasCompletedOnboarding": true})
    )

    origin = Path.join(tmp, "origin")
    seed_origin(origin, Path.join(tmp, "seed"))
    own_tmux_server(home)
    server = start_supervised!(HookServer)
    :ok = StateKeeper.update(%Column{card: @card, column: "Build"})

    # ClaudeCode is the Engineer of the app, so the SessionEnd Sensor counts the tokens of the real transcripts.
    engineer = Application.fetch_env!(:conductor, :ai_session)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, :ai_session, ClaudeCode)

    on_exit(fn ->
      Application.put_env(:conductor, :ai_session, engineer)
      Application.put_env(:conductor, ClaudeCode, config)
    end)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config,
        folder: Path.join(tmp, "engineers"),
        repo_base: origin,
        claude_settings: Path.join(home, ".claude.json"),
        claude_projects: Path.join(home, ".claude/projects"),
        keys_pause: 500,
        api_urls: [HookServer.url(server)]
      )
    )

    :ok
  end

  test "Ctrl-C twice ends a real Engineer session, and Conductor holds its exit and its tokens (conductor#117)" do
    IO.puts("claude #{elem(System.cmd("claude", ["--version"]), 0)}")
    assert ClaudeCode.start(@card, "Reply with the one word: done. Use no tool.") == :ok
    wait_turn()

    tmux!(["send-keys", "-t", @session, "C-c"])
    Process.sleep(500)
    tmux!(["send-keys", "-t", @session, "C-c"])
    wait_end()

    assert [%SessionEnd{exit_code: 0, tokens: tokens} = ended] = SessionEnds.of_card(@card)
    IO.puts("the end of the session: #{inspect(ended)}")
    assert tokens.output > 0
    assert tokens.input + tokens.cache_write + tokens.cache_read > 0
  end

  # Waits until the session ended its first turn: the line "✻ <verb> for <n>s" that Claude Code shows at the end of a
  # turn. The test polls the screen of a program outside the VM, so no message tells it when a turn ends.
  defp wait_turn(tries \\ 60)

  defp wait_turn(0),
    do: flunk("no turn ended in 2 minutes:\n#{tmux!(["capture-pane", "-p", "-t", @session])}")

  defp wait_turn(tries) do
    unless tmux!(["capture-pane", "-p", "-t", @session]) =~ ~r/^✻ .* for \d+s/mu do
      Process.sleep(2_000)
      wait_turn(tries - 1)
    end
  end

  # Waits until the wrapper ended the session: after `claude`, the report, then the session's end.
  defp wait_end(tries \\ 40)
  defp wait_end(0), do: flunk("the session did not end in 20 seconds after Ctrl-C twice")

  defp wait_end(tries) do
    if ClaudeCode.running?(@card) do
      Process.sleep(500)
      wait_end(tries - 1)
    end
  end

  defp seed_origin(origin, seed) do
    git!(["init", "--quiet", "--bare", Path.join(origin, "conductor.git")])
    git!(["clone", "--quiet", Path.join(origin, "conductor.git"), seed])

    git!(
      ~w(-C #{seed} -c user.name=check -c user.email=check@localhost commit --quiet --allow-empty -m start)
    )

    git!(["-C", seed, "push", "--quiet", "origin", "HEAD"])
  end

  # A tmux server of its own, in its own socket folder, as in the test of conductor#223: ClaudeCode runs the plain
  # `tmux`, the sessions of the real Engineers stay out of reach, and the server holds HOME for each session.
  # The socket folder is short, not in the test's tmp_dir: a socket path has at most 107 bytes.
  defp own_tmux_server(home) do
    socket_folder =
      Path.join(System.tmp_dir!(), "conductor-117-#{System.unique_integer([:positive])}")

    File.mkdir_p!(socket_folder)
    saved = for name <- ~w(TMUX TMUX_TMPDIR), do: {name, System.get_env(name)}
    System.delete_env("TMUX")
    System.put_env("TMUX_TMPDIR", socket_folder)

    on_exit(fn -> stop_tmux_server(socket_folder, saved) end)

    unset = for name <- ~w(ANTHROPIC_API_KEY CLAUDECODE CLAUDE_CODE_ENTRYPOINT), do: {name, nil}

    {_out, 0} =
      System.cmd("tmux", ~w(-f /dev/null new-session -d -s hold), env: [{"HOME", home} | unset])
  end

  # Ends the tmux server of the test, and puts back the TMUX values of the VM.
  defp stop_tmux_server(socket_folder, saved) do
    env = [{"TMUX_TMPDIR", socket_folder}, {"TMUX", nil}]
    _done = System.cmd("tmux", ["kill-server"], env: env, stderr_to_stdout: true)
    File.rm_rf(socket_folder)
    Enum.each(saved, fn {name, value} -> restore_env(name, value) end)
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp tmux!(args) do
    {out, 0} = System.cmd("tmux", args)
    out
  end

  defp git!(args) do
    {_out, 0} = System.cmd("git", args, stderr_to_stdout: true)
    :ok
  end
end
