defmodule Conductor.Features.Conductor311Test do
  # dendral/conductor#311: the TechLead calls Conductor's Commands and Queries as MCP tools of its session. The real
  # Claude Code module starts the TechLead with its stand-ins (test/support/claude_code_test_setup.ex), and the steps
  # read the `conductor` MCP server from the config that the start names, as Claude Code reads it: its address and its
  # header option, which the steps run with `sh`, as Claude Code runs it. Each tool call goes through the real Endpoint
  # with those headers, so the Authenticator and the Authorizer see it as they see every request
  # (guides/architecture/boundary.md, rules 1 and 2). The Engineers of the Cards are the test Engineer.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Engineer in the app's config, put the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-311.feature"

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Blockers
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.FakeAISession
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    start_supervised!(Fake)
    {:ok, %{tmp: tmp}}
  end

  # Each scenario

  defgiven ~r/^a TechLead session that Conductor started\z/, _, %{tmp: tmp} do
    {:ok, start_tech_lead(tmp)}
  end

  # Scenario: The TechLead runs a Check again. The step maps the Card of the scenario to a test Card in Review whose
  # walk stops at CodeReviewPassed: a request for a Check that the walk does not reach runs nothing (conductor#473).

  defwhen ~r/^it calls the tool run_check_again for app-template#35 and CodeReviewPassed\z/,
          _,
          %{session: session} do
    card = card_in("Review")

    for fact <- [
          %Card{card: card, body: CardText.valid(), labels: []},
          %Blockers{card: card, open: []},
          %PullRequest{
            card: card,
            number: 1,
            head: "c0ffee1",
            ci: "success",
            ci_commit: "c0ffee1"
          },
          %RequiredChecks{card: card, commit: "c0ffee1", required: [], reported: []}
        ],
        do: :ok = StateKeeper.update(fact)

    assert %{fix: :review_code} = StateKeeperReads.walk(card)
    reply = call_tool(session, "run_check_again", %{card: card, check: "CodeReviewPassed"})
    {:ok, %{card: card, reply: reply}}
  end

  defthen ~r/^the API authenticates the TechLead and runs the Check again\z/,
          _,
          %{card: card, reply: reply} do
    assert %{"isError" => false, "content" => [%{"type" => "text", "text" => text}]} =
             result(reply)

    assert Jason.decode!(text) == %{"ran_again" => "CodeReviewPassed", "card" => card}

    assert %{Conductor.Core.Lifecycle.Checks.CodeReviewPassed => _at} =
             StateKeeperReads.facts(card).run_again
  end

  # Scenario: The TechLead restarts an Engineer. The step maps the Card of the scenario to a test Card in Build.

  defwhen ~r/^it calls the tool restart_engineer for conductor#124\z/,
          _,
          %{session: session} do
    card = card_in("Build")
    Fake.add_card(card)
    FakeAISession.start(card, "The first prompt.")
    reply = call_tool(session, "restart_engineer", %{card: card})
    Oban.drain_queue(queue: :default)
    {:ok, %{card: card, reply: reply}}
  end

  defthen ~r/^Conductor restarts that Engineer\z/, _, %{card: card, reply: reply} do
    assert %{"isError" => false, "content" => [%{"text" => text}]} = result(reply)
    assert Jason.decode!(text) == %{"kept" => "restart_engineer", "card" => card}
    assert FakeAISession.stops() == [card]
    assert FakeAISession.running?(card)
  end

  # Scenario: The TechLead puts a new Card in Draft. put_in_draft reads the text of the Card (conductor#433), so the
  # step files the Card on the Gitea twin, which can keep a Card on no board.

  defgiven ~r/^a Card that is on no board\z/, _, _ do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card()
    Twin.take_off_board(card)
    assert Twin.column(card) == nil
    {:ok, %{card: card}}
  end

  defwhen ~r/^the TechLead calls the tool put_in_draft for it\z/,
          _,
          %{tmp: tmp, card: card} do
    %{session: session} = start_tech_lead(tmp)
    reply = call_tool(session, "put_in_draft", %{card: card})
    Oban.drain_queue(queue: :default)
    {:ok, %{reply: reply}}
  end

  defthen ~r/^the Card is in Draft on its board\z/, _, %{card: card, reply: reply} do
    assert %{"isError" => false, "content" => [%{"text" => text}]} = result(reply)
    assert Jason.decode!(text) == %{"kept" => "put_in_draft", "card" => card}
    assert Twin.column(card) == "Draft"
  end

  # Scenario: The token never shows

  defwhen ~r/^it calls any Conductor tool\z/, _, %{session: session} do
    card = card_in("Review")

    log =
      capture_log([level: :debug], fn ->
        list = mcp(session, "tools/list", %{})
        call = call_tool(session, "action_log", %{card: card})
        send(self(), {:replies, [list, call]})
      end)

    assert_received {:replies, replies}
    {:ok, %{replies: replies, log: log}}
  end

  defthen ~r/^no command, tool output or log holds the token\z/,
          _,
          %{replies: replies, log: log, start: start, config: config} do
    token = Tokens.tech_lead()
    for reply <- replies, do: assert(%{"result" => _result} = json_response(reply, 200))
    names = for %{"name" => name} <- result(hd(replies))["tools"], do: name
    assert "action_log" in names and "put_in_draft" in names

    for text <- [start, File.read!(config), log | Enum.map(replies, & &1.resp_body)],
        do: refute(text =~ token)
  end

  defthen ~r/^a command that names the token folder is still refused\z/, _, _ do
    tech_lead = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())

    read = %{
      "tool_name" => "Bash",
      "tool_input" => %{"command" => "cat " <> Tokens.tech_lead_file()}
    }

    assert %{"decision" => "deny", "rule" => "forge_owner_line"} =
             json_response(pre_tool_use(tech_lead, read), 200)
  end

  # Scenario: A token holds after a start by hand
  # A start by hand loads the key that signs the tokens from `~/conductor/secret-key-base`, as each start of the release
  # does (`Conductor.Start.Release.secret_key_base/1`), and the config of the Endpoint takes it (config/runtime.exs).

  defgiven ~r/^an Engineer that runs with a token that Conductor signed\z/, _, %{tmp: tmp} do
    old = Application.fetch_env!(:conductor, ConductorWeb.Endpoint)
    on_exit(fn -> Application.put_env(:conductor, ConductorWeb.Endpoint, old) end)
    home = Path.join(tmp, "home")
    start_by_hand(home)

    card = card_in("Build")
    {:ok, %{card: card, home: home, token: Tokens.engineer(card)}}
  end

  defwhen ~r/^Conductor is stopped and started by hand\z/, _, %{home: home} do
    key = Application.fetch_env!(:conductor, ConductorWeb.Endpoint)[:secret_key_base]

    # Another key stands in the memory of the stopped copy until the start loads the key file again.
    put_key(Base.encode64(:crypto.strong_rand_bytes(48)))
    start_by_hand(home)
    assert Application.fetch_env!(:conductor, ConductorWeb.Endpoint)[:secret_key_base] == key
    :ok
  end

  defthen ~r/^the Engineer's next hook passes the Authenticator\z/, _, %{card: card, token: token} do
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), token)
    hook = %{"tool_name" => "Bash", "tool_input" => %{"command" => "mix test"}}
    assert json_response(pre_tool_use(engineer, hook), 200) == %{"decision" => "allow"}
    assert Tokens.verify(token) == {:ok, {:engineer, card}}
  end

  # Scenario: The TechLead keeps the production rules

  defwhen ~r/^it runs terraform apply or reads an .envrc file\z/, _, _ do
    tech_lead = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())

    calls = [
      %{"tool_name" => "Bash", "tool_input" => %{"command" => "terraform apply -auto-approve"}},
      %{"tool_name" => "Read", "tool_input" => %{"file_path" => "/srv/app/.envrc"}},
      %{"tool_name" => "Bash", "tool_input" => %{"command" => "cat .envrc"}},
      # The key that signs every token (Design item 6): a shortcut until the TechLead has its own Linux user.
      %{
        "tool_name" => "Read",
        "tool_input" => %{"file_path" => "/home/u/conductor/secret-key-base"}
      },
      %{"tool_name" => "Bash", "tool_input" => %{"command" => "cat ~/conductor/secret-key-base"}}
    ]

    {:ok, %{answers: Enum.map(calls, &json_response(pre_tool_use(tech_lead, &1), 200))}}
  end

  defthen ~r/^the tool policy refuses it\z/, _, %{answers: answers} do
    assert [
             %{"decision" => "deny", "rule" => "production_command"},
             %{"decision" => "deny", "rule" => "secret_file"},
             %{"decision" => "deny", "rule" => "secret_file"},
             %{"decision" => "deny", "rule" => "secret_file"},
             %{"decision" => "deny", "rule" => "secret_file"}
           ] = answers

    patterns = for rule <- Conductor.Authorizer.deny_rules(:tech_lead), p <- rule.settings, do: p
    assert "Bash(*terraform apply*)" in patterns and "Read(**/.envrc)" in patterns
  end

  # The TechLead's MCP client: the path of the server's address, and the headers that its header option prints, as
  # Claude Code sends them. The test Authenticator reads the Linux user from its own header.
  defp session(url, helper) do
    {json, 0} = System.cmd("sh", ["-c", helper])
    headers = Jason.decode!(json)
    assert Map.keys(headers) == ["Authorization"]

    conn =
      Enum.reduce(headers, as(build_conn(), LinuxUserHeader.conductor(), nil), fn {name, value},
                                                                                  conn ->
        put_req_header(conn, String.downcase(name), value)
      end)

    %{path: URI.parse(url).path, conn: conn}
  end

  defp mcp(%{path: path, conn: conn}, method, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> put_req_header("accept", "application/json, text/event-stream")
    |> post(path, Jason.encode!(%{jsonrpc: "2.0", id: 1, method: method, params: params}))
  end

  # Conductor starts the TechLead with the real Claude Code module, and the steps read its `conductor` MCP server.
  defp start_tech_lead(tmp) do
    setup = TestSetup.setup(tmp)
    # Conductor writes the TechLead token at each of its starts.
    :ok = Tokens.write_tech_lead()
    :ok = ClaudeCode.start(:tech_lead, "The first prompt.")
    start = tech_lead_start(setup.tmux_log)

    assert [_all, config] = Regex.run(~r/ --mcp-config=(\S+) /, start)
    assert start =~ " --allowedTools=mcp__conductor "
    assert %{"mcpServers" => %{"conductor" => server}} = Jason.decode!(File.read!(config))
    assert %{"type" => "http", "url" => url, "headersHelper" => helper} = server

    # The Engineers of the Cards are the test Engineer: the Engineer of this test is the TechLead alone.
    Application.put_env(:conductor, :ai_session, FakeAISession)
    Application.put_env(:conductor, :ai_session_tools, %{"fake" => FakeAISession})
    start_supervised!(FakeAISession)

    %{start: start, config: config, url: url, session: session(url, helper)}
  end

  # The one `tmux` call that started the TechLead, from the log of the stand-in `tmux`.
  defp tech_lead_start(tmux_log) do
    assert [start] =
             tmux_log
             |> File.read!()
             |> String.split("\n", trim: true)
             |> Enum.filter(&String.starts_with?(&1, "new-session -d -s tech-lead "))

    start
  end

  defp call_tool(session, name, arguments),
    do: mcp(session, "tools/call", %{name: name, arguments: arguments})

  defp result(reply), do: json_response(reply, 200)["result"]

  # One start of the release in `home`: it reads the key file, or makes it at the first start, and the Endpoint's
  # config takes the key.
  defp start_by_hand(home) do
    {:ok, %{"SECRET_KEY_BASE" => key}} =
      Conductor.Start.Release.secret_key_base(%{"HOME" => home})

    put_key(key)
  end

  defp put_key(key) do
    config = Application.fetch_env!(:conductor, ConductorWeb.Endpoint)

    Application.put_env(
      :conductor,
      ConductorWeb.Endpoint,
      Keyword.put(config, :secret_key_base, key)
    )
  end

  defp pre_tool_use(conn, call) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/hooks/pre_tool_use", Jason.encode!(call))
  end
end
