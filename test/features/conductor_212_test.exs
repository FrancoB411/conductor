defmodule Conductor.Features.Conductor212Test do
  # dendral/conductor#212: the Owner or the TechLead restarts one Card's Engineer, or swaps its model or its AI Coding
  # Tool, while the other Engineers keep running. The steps run the real Claude Code Engineer with its stand-ins
  # (test/support/claude_code_test_setup.ex): the stand-in tmux records each call and keeps the list of sessions. The
  # Owner and the TechLead send the Command through the real Endpoint, and ObanUniqueJob runs it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-212.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    start_supervised!(Fake)
    setup = TestSetup.setup(tmp)
    # Claude Code quits after "/exit", as it does on the workstation (conductor#58).
    System.put_env("FAKE_TMUX_QUITS", "1")
    on_exit(fn -> System.delete_env("FAKE_TMUX_QUITS") end)
    {:ok, Map.put(setup, :conn, build_conn())}
  end

  # Scenario: The Owner swaps the model of one Engineer

  defgiven ~r/^two Cards in Build, each with a running Engineer\z/, _, %{card: first} do
    second = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(second)
    for card <- [first, second], do: running_in_build(card)
    {:ok, %{second: second}}
  end

  defwhen ~r/^the Owner sends the Command to swap the model of the first Card to another model\z/,
          _,
          %{conn: conn, card: card, tmux_log: log} do
    File.write!(log, "")
    owner = as(conn, LinuxUserHeader.owner(), nil)
    reply = restart(owner, %{card: card, model: "sonnet"})
    {:ok, %{reply: reply}}
  end

  defthen ~r/^the first Engineer restarts on the new model with its first prompt, and the second Engineer keeps its session\z/,
          _,
          %{reply: reply, card: card, second: second, tmux_log: log} do
    assert %{"kept" => "restart_engineer", "card" => ^card} = json_response(reply, 202)
    calls = String.split(File.read!(log), "\n", trim: true)
    first = session(card)

    # The first Engineer quits the way a person quits, then starts again on the new model with its first prompt.
    assert Enum.find_index(calls, &(&1 == "send-keys -t =#{first}: -l /exit")) <
             Enum.find_index(calls, &String.starts_with?(&1, "new-session -d -s #{first} "))

    assert [start] = Enum.filter(calls, &String.starts_with?(&1, "new-session -d -s #{first} "))

    # The model flag, then the flags of the `conductor` MCP server (conductor#341), then the first prompt.
    assert start =~
             ~r/ --model sonnet --mcp-config=\S+ --allowedTools=mcp__conductor You are the Engineer of Card #{card}\./

    assert AISession.running?(card)

    # The second Engineer gets no key and no new session: it keeps its session.
    refute Enum.any?(calls, &(&1 =~ session(second) and not (&1 =~ "has-session")))
    assert AISession.running?(second)
  end

  # Scenario: A restart keeps unpushed work

  defgiven ~r/^an Engineer with unpushed commits\z/, _, %{card: card, clone: dir} do
    running_in_build(card)
    File.write!(Path.join(dir, "work.txt"), "unpushed work")
    git(dir, ["add", "work.txt"])
    git(dir, ["-c", "user.name=e", "-c", "user.email=e@x", "commit", "-q", "-m", "work"])
    {:ok, %{dir: dir, head: head(dir)}}
  end

  defwhen ~r/^the TechLead restarts it\z/, _, %{conn: conn, card: card, tmux_log: log} do
    File.write!(log, "")
    tech_lead = as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())
    {:ok, %{reply: restart(tech_lead, %{card: card})}}
  end

  defthen ~r/^the clone keeps the commits, and the new session starts in the same clone\z/,
          _,
          %{reply: reply, card: card, dir: dir, head: head, tmux_log: log} do
    assert %{"kept" => "restart_engineer"} = json_response(reply, 202)
    assert head(dir) == head
    assert File.read!(Path.join(dir, "work.txt")) == "unpushed work"

    assert File.read!(log) =~ "send-keys -t =#{session(card)}: -l /exit\n"
    assert File.read!(log) =~ "new-session -d -s #{session(card)} -c #{dir} "
    assert AISession.running?(card)
  end

  defp running_in_build(card) do
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    assert AISession.start(card, [], nil) == :ok
  end

  defp restart(conn, body) do
    reply =
      conn
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> post("/api/commands/restart_engineer", Jason.encode!(body))

    Oban.drain_queue(queue: :default)
    reply
  end

  defp session(card), do: "card-" <> String.replace(card, "#", "-")

  defp head(dir), do: git(dir, ["rev-parse", "HEAD"])

  defp git(dir, args) do
    {out, 0} = System.cmd("git", ["-C", dir | args], stderr_to_stdout: true)
    out
  end
end
