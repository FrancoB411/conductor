defmodule Conductor.Features.Conductor117Test do
  # dendral/conductor#117: when an Engineer session ends, Conductor records its exit and its token counts, even after a
  # crash.
  #
  # The steps run the real wrapper. `ClaudeCode.start/2` starts the session as on the workstation: the stand-in tmux
  # (test/support/claude_code_test_setup.ex) runs the session's command, which is the wrapper around `claude`. A
  # stand-in claude (test/fixtures/session_end/claude) writes a recorded transcript of Claude Code, then ends as the
  # step says. The wrapper sends the end to a real server of the Endpoint on a free port (test/support/hook_server.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config and the PATH, and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-117.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.SessionEnds
  alias Conductor.Test.HookServer
  alias Conductor.Test.TokenFiles

  @transcript Path.expand("test/fixtures/transcripts/one-line-per-message.jsonl")
  @stand_in Path.expand("test/fixtures/session_end")
  @report Path.expand("priv/adapters/claude_code/session_end.exs")
  @envs ~w(FAKE_CLAUDE_TRANSCRIPT FAKE_CLAUDE_TRANSCRIPT_TO FAKE_CLAUDE_ENDED_AT FAKE_CLAUDE_END)

  # The tokens of the recorded transcript: the sums of its two messages, the same numbers as the totals that Claude
  # Code wrote for the session's model in the transcript's `cost-state` line.
  @tokens %{input: 4, cache_write: 23_886, output: 139, cache_read: 64_147}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Conductor.Adapters.GitHost.Fake)
    tmp = Path.join(System.tmp_dir!(), "conductor-117-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    on_exit(fn -> Enum.each(@envs, &System.delete_env/1) end)
    {:ok, %{tmp: tmp}}
  end

  # Scenarios: A session that ends reports its exit and its tokens; A session that crashes still reports

  defgiven ~r/^an Engineer session that the ClaudeCode Adapter started in its wrapper\z/,
           _,
           %{tmp: tmp} do
    session = engineer(tmp)
    server = start_supervised!(HookServer)
    api(session, [HookServer.url(server)])
    {:ok, %{session: session}}
  end

  defwhen ~r/^the AI Coding Tool ends with exit code (?<code>\d+)\z/,
          %{code: code},
          %{session: session} do
    run(session, "exit:" <> code)
  end

  defwhen ~r/^the AI Coding Tool stops with a signal\z/, _, %{session: session} do
    run(session, "kill")
  end

  defthen ~r/^Conductor records the end of the session, exit code 0 and its token counts, for the Card\z/,
          _,
          %{session: session} do
    assert [%SessionEnd{exit_code: 0, tokens: @tokens} = ended] =
             SessionEnds.of_card(session.card)

    assert ended.card == session.card
    assert ended.started_at <= ended.ended_at
  end

  defthen ~r/^Conductor records the end of the session with the code of the signal and the token counts it used\z/,
          _,
          %{session: session} do
    # A shell gives 128 plus the number of the signal; KILL is signal 9.
    assert [%SessionEnd{exit_code: 137, tokens: @tokens}] = SessionEnds.of_card(session.card)
  end

  # Scenario: A wrapper that the API does not answer gives up in time

  defgiven ~r/^the API does not answer in 2 seconds\z/, _, %{tmp: tmp} do
    session = engineer(tmp)
    {url, silent} = HookServer.silent()
    on_exit(fn -> Process.exit(silent, :kill) end)
    api(session, [url])
    {:ok, %{session: session}}
  end

  defwhen ~r/^the AI Coding Tool of an Engineer ends\z/, _, %{session: session} do
    {:ok, _ran} = run(session, "exit:0")
    {:ok, %{wrapper_ended: System.os_time(:millisecond)}}
  end

  defthen ~r/^the wrapper ends in 10 seconds or less, and writes the unsent report to the log of the session\z/,
          _,
          %{session: session, wrapper_ended: wrapper_ended} do
    # The limit leaves room for the start of Elixir on a busy machine (conductor#342). The wrapper's own wait for the
    # API stays well below it, so a wrapper that hangs still goes past the limit.
    hook_secs = Application.fetch_env!(:conductor, ClaudeCode) |> Keyword.fetch!(:hook_secs)
    assert hook_secs * 1_000 <= 10_000 / 2

    tool_ended = session.ended_at |> File.read!() |> String.to_integer()
    assert wrapper_ended - tool_ended <= 10_000

    log = File.read!(Path.join(session.folder, "#{session.name}.log"))
    assert log =~ "not sent"
    assert log =~ ~s("card":"#{session.card}")
    assert log =~ ~s("exit_code":0)
    assert SessionEnds.of_card(session.card) == []
  end

  # Scenario: A session reports only for its own Card

  defgiven ~r/^the Engineer token of Card A\z/, _, %{tmp: tmp} do
    card_a = in_build()
    token_file = Path.join(tmp, "token-a")
    File.write!(token_file, TokenFiles.engineer(card_a))
    {:ok, %{card_a: card_a, tmp: tmp, token_file: token_file}}
  end

  defwhen ~r/^a wrapper sends the end of a session for Card B with it\z/,
          _,
          %{tmp: tmp, token_file: token_file} do
    card_b = in_build()
    server = start_supervised!(HookServer)
    log = Path.join(tmp, "card-b.log")

    # The report of the session wrapper, as the wrapper runs it when `claude` ends with 0, with Card B in place of the
    # Card of its token.
    {_out, status} =
      System.cmd(
        System.find_executable("elixir"),
        ["--erl", "+Bi", @report, card_b, token_file, log, "2.0", HookServer.url(server)] ++
          ["1796400000", "0"],
        stderr_to_stdout: true
      )

    {:ok, %{card_b: card_b, status: status, log: log}}
  end

  defthen ~r/^the Authenticator refuses it, and Conductor records nothing for Card B\z/,
          _,
          %{card_a: card_a, card_b: card_b, status: status, log: log} do
    assert status == 0
    assert SessionEnds.of_card(card_b) == []
    assert SessionEnds.of_card(card_a) == []
    assert File.read!(log) =~ "403"
  end

  # A new Card in Build, whose Engineer the real Adapter starts: the clone, the token, the settings and the stand-ins.
  defp engineer(tmp) do
    setup = TestSetup.setup(tmp)
    :ok = StateKeeper.update(%Column{card: setup.card, column: "Build"})
    System.put_env("PATH", @stand_in <> ":" <> System.get_env("PATH"))
    name = setup.card |> String.replace("#", "-")
    ended_at = Path.join(tmp, "ended-at")

    # Claude Code keeps the transcripts of a folder in `~/.claude/projects/<the folder, each character that is not a
    # letter or a digit as ->`, in the home of the Card's Linux user (conductor#107).
    folder = String.replace(setup.clone, ~r/[^a-zA-Z0-9]/, "-")
    to = Path.join([setup.home, ".claude/projects", folder, "session.jsonl"])
    System.put_env("FAKE_CLAUDE_TRANSCRIPT", @transcript)
    System.put_env("FAKE_CLAUDE_TRANSCRIPT_TO", to)
    System.put_env("FAKE_CLAUDE_ENDED_AT", ended_at)

    %{card: setup.card, folder: setup.home, name: name, ended_at: ended_at}
  end

  # The session's wrapper sends the end to the API at `urls`.
  defp api(_session, urls) do
    config = Application.fetch_env!(:conductor, ClaudeCode)
    Application.put_env(:conductor, ClaudeCode, Keyword.put(config, :api_urls, urls))
  end

  # Starts the session; the stand-in tmux runs the session wrapper, whose stand-in claude ends by `how`.
  defp run(session, how) do
    System.put_env("FAKE_CLAUDE_END", how)
    assert ClaudeCode.start(session.card, "the first prompt") == :ok
    {:ok, %{session: session}}
  end

  defp in_build do
    card = "conductor##{System.unique_integer([:positive])}"
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    card
  end
end
