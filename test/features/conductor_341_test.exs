defmodule Conductor.Features.Conductor341Test do
  # dendral/conductor#341: an Engineer reads the failed lines of its own red CI with the Conductor tool ci_log, so it
  # never needs a Gitea login or token. The real Claude Code module starts the Engineer with its stand-ins
  # (test/support/claude_code_test_setup.ex), and the steps read the `conductor` MCP server from the config that the
  # start names, as Claude Code reads it: its address and its header option, which the steps run with `sh`, as Claude
  # Code runs it. Each tool call goes through the real Endpoint with those headers, so the Authenticator and the
  # Authorizer see it as they see every request (guides/architecture/boundary.md, rules 1 and 2). The test GitHost
  # holds the CI log; test/conductor/adapters/git_host/gitea_test.exs proves the Gitea calls that read it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Engineer in the app's config, put the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-341.feature"

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.TellEngineer
  alias Conductor.Core.Facts.Column
  alias Conductor.FakeAISession
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint
  @moduletag :tmp_dir

  # The bound of each answer of a tool (the rule "A tool answer stays bounded" of the Card).
  @bound 40_000
  @job "CI / test (pull_request)"
  @head "c0ffee1"

  # The test GitHost holds the pull requests and the CI logs. The API reads the time from the StateKeeper
  # (conductor#126).
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    :ok = Conductor.Test.APIRequests.clock_fact()
    {:ok, %{tmp: tags.tmp_dir}}
  end

  # Scenario: The Engineer reads the failed lines of its red CI

  defgiven ~r/^a Card whose newest commit has a failed CI job with a 4 MB log\z/,
           _,
           %{tmp: tmp} do
    %{card: card} = setup = TestSetup.setup(tmp)
    log = four_mb_log()
    assert byte_size(log) >= 4_000_000
    red(card, log)
    {:ok, %{card: card, session: start_engineer(setup)}}
  end

  defwhen ~r/^the Engineer of the Card calls ci_log with its Card\z/,
          _,
          %{card: card, session: session} do
    {:ok, %{text: tool_text(call_tool(session, "ci_log", %{card: card}))}}
  end

  defthen ~r/^the answer names each failed job and holds its result line, each failure block and its last 50 lines\z/,
          _,
          %{card: card, text: text} do
    assert %{"isError" => false, "text" => json} = text

    assert %{
             "card" => ^card,
             "commit" => @head,
             "ci" => "failure",
             "summary" => summary,
             "jobs" => [job]
           } = Jason.decode!(json)

    assert summary =~ "CI failed on commit #{@head}"
    assert %{"name" => @job, "result" => result, "failures" => failures} = job
    assert result == ["1312 tests, 2 failures"]
    assert [first, second] = failures
    assert first =~ "1) test the Engineer reads its log (Conductor.LogTest)"
    assert first =~ "Assertion with == failed"
    assert second =~ "2) test the log stays bounded (Conductor.BoundTest)"

    last = String.split(job["last_lines"], "\n")
    assert length(last) == 50
    assert List.last(last) == "make: *** [Makefile:12: precommit] Error 2"
    # The answer holds no timestamp of the runner and no colour code.
    refute json =~ "2026-12-07T"
    refute json =~ "\\u001b"
    {:ok, %{json: json}}
  end

  defthen ~r/^the answer is 40,000 characters or less\z/, _, %{json: json} do
    assert String.length(json) <= @bound
    :ok
  end

  # Scenario: An Engineer reads only its own Card

  defgiven ~r/^the Engineers of two Cards\z/, _, %{tmp: tmp} do
    %{card: first} = setup = TestSetup.setup(tmp)
    second = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(second)
    :ok = StateKeeper.update(%Column{card: second, column: "Build"})
    red(second, "1 test, 1 failure\n")
    {:ok, %{first: first, second: second, session: start_engineer(setup)}}
  end

  defwhen ~r/^the Engineer of the first Card calls ci_log with the second Card\z/,
          _,
          %{session: session, second: second} do
    {:ok, %{text: tool_text(call_tool(session, "ci_log", %{card: second}))}}
  end

  defthen ~r/^the Authorizer refuses it\z/, _, %{text: text, second: second} do
    assert %{"isError" => true, "text" => json} = text
    assert Jason.decode!(json)["reason"] == "the Role engineer may not read_ci_log on #{second}"
    refute json =~ "1 failure"
    :ok
  end

  # Scenario: A green CI has no failed lines

  defgiven ~r/^a Card whose newest commit has green CI\z/, _, %{tmp: tmp} do
    %{card: card} = setup = TestSetup.setup(tmp)
    :ok = Fake.open_pull_request(card, @head)
    :ok = Fake.ci_passed(card)
    {:ok, %{card: card, session: start_engineer(setup)}}
  end

  defwhen ~r/^the Engineer calls ci_log\z/, _, %{card: card, session: session} do
    {:ok, %{text: tool_text(call_tool(session, "ci_log", %{card: card}))}}
  end

  defthen ~r/^the answer says that CI passed on that commit\z/, _, %{card: card, text: text} do
    assert %{"isError" => false, "text" => json} = text

    assert Jason.decode!(json) == %{
             "card" => card,
             "commit" => @head,
             "ci" => "success",
             "summary" => "CI passed on commit #{@head}.",
             "jobs" => []
           }

    :ok
  end

  # Scenario: The CI-red prompt names the tool

  defgiven ~r/^a Card whose CI ends red\z/, _, _ do
    old = Application.fetch_env!(:conductor, :ai_session)
    on_exit(fn -> Application.put_env(:conductor, :ai_session, old) end)
    Application.put_env(:conductor, :ai_session, FakeAISession)
    start_supervised!(FakeAISession)
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    red(card, "1 test, 1 failure\n")
    :ok = FakeAISession.start(card, "The first prompt.")
    {:ok, %{card: card}}
  end

  defwhen ~r/^Conductor tells the Engineer\z/, _, %{card: card} do
    :ok = TellEngineer.run(Scope.system(), %{card: card, commit: @head})
    :ok
  end

  defthen ~r/^the prompt says to call ci_log, and does not say to open the log\z/,
          _,
          %{card: card} do
    assert [{^card, prompt}] =
             for({:tell, ^card, text} <- FakeAISession.calls(), do: {card, text})

    assert prompt =~ "CI ended red on commit #{@head}"
    assert prompt =~ "call the tool ci_log with #{card}"
    refute prompt =~ ~r/(read|open) the log/i
    :ok
  end

  # The Card's pull request, whose newest commit has red CI: the one job @job failed with `log`.
  defp red(card, log) do
    :ok = Fake.open_pull_request(card, @head)
    :ok = Fake.ci_failed(card)
    :ok = Fake.put_job_logs(card, [%{name: @job, log: log}])
  end

  # Conductor starts the Engineer of the Card with the real Claude Code module, and the steps read its `conductor` MCP
  # server from the config that its start names.
  defp start_engineer(%{card: card, tmux_log: tmux_log}) do
    # The Engineer token of a Card holds while the StateKeeper holds its column.
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    :ok = ClaudeCode.start(card, "Build the Card")

    start = engineer_start(tmux_log, card)
    assert [_all, config] = Regex.run(~r/ --mcp-config=(\S+) /, start)
    assert start =~ " --allowedTools=mcp__conductor "
    assert %{"mcpServers" => %{"conductor" => server}} = Jason.decode!(File.read!(config))
    assert %{"type" => "http", "url" => url, "headersHelper" => helper} = server
    session(card, url, helper)
  end

  # The one `tmux` call that started the Engineer of `card`, from the log of the stand-in `tmux`.
  defp engineer_start(tmux_log, card) do
    prefix = "new-session -d -s #{Scope.engineer_name(card)} "
    lines = tmux_log |> File.read!() |> String.split("\n", trim: true)
    assert [start] = Enum.filter(lines, &String.starts_with?(&1, prefix))
    start
  end

  # The Engineer's MCP client: the path of the server's address, and the headers that its header option prints, as
  # Claude Code sends them. The test Authenticator reads the Linux user from its own header.
  defp session(card, url, helper) do
    {json, 0} = System.cmd("sh", ["-c", helper])
    headers = Jason.decode!(json)
    assert Map.keys(headers) == ["Authorization"]

    conn =
      Enum.reduce(headers, as(build_conn(), LinuxUserHeader.card_user(card), nil), fn {name,
                                                                                       value},
                                                                                      conn ->
        put_req_header(conn, String.downcase(name), value)
      end)

    %{path: URI.parse(url).path, conn: conn}
  end

  defp call_tool(%{path: path, conn: conn}, name, arguments) do
    conn
    |> put_req_header("content-type", "application/json")
    |> put_req_header("accept", "application/json, text/event-stream")
    |> post(
      path,
      Jason.encode!(%{
        jsonrpc: "2.0",
        id: 1,
        method: "tools/call",
        params: %{name: name, arguments: arguments}
      })
    )
  end

  defp tool_text(reply) do
    assert %{
             "result" => %{"content" => [%{"type" => "text", "text" => text}], "isError" => error}
           } =
             json_response(reply, 200)

    %{"isError" => error, "text" => text}
  end

  # A log of a red `mix test` job, as the Gitea runner writes it: each line starts with its time, and the tool's output
  # holds colour codes. About 4 MB of passing lines, two failure blocks, the result line, and the end of the job.
  defp four_mb_log do
    stamp = "2026-12-07T22:01:02.1234567Z "

    noise =
      for n <- 1..30_000, do: "#{stamp}\e[32m.\e[0m Compiling lib/conductor/module_#{n}.ex\n"

    failures = """
    #{stamp}
    #{stamp}  1) test the Engineer reads its log (Conductor.LogTest)
    #{stamp}     test/conductor/log_test.exs:12
    #{stamp}     \e[31mAssertion with == failed\e[0m
    #{stamp}     code:  assert CILog.answer(log) == :ok
    #{stamp}     left:  :error
    #{stamp}     right: :ok
    #{stamp}     stacktrace:
    #{stamp}       test/conductor/log_test.exs:14: (test)
    #{stamp}
    #{stamp}.......
    #{stamp}  2) test the log stays bounded (Conductor.BoundTest)
    #{stamp}     test/conductor/bound_test.exs:30
    #{stamp}     Expected truthy, got false
    #{stamp}     code: assert String.length(text) <= 40_000
    #{stamp}
    """

    tail =
      for(n <- 1..60, do: "#{stamp}Excluding tag :real_claude (#{n})\n") ++
        [
          "#{stamp}Finished in 112.3 seconds (40.1s async, 72.2s sync)\n",
          "#{stamp}\e[31m1312 tests, 2 failures\e[0m\n",
          "#{stamp}make: *** [Makefile:12: precommit] Error 2\n"
        ]

    IO.iodata_to_binary([noise, failures, noise, tail])
  end
end
