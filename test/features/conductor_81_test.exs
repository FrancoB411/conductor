defmodule Conductor.Features.Conductor81Test do
  # dendral/conductor#81: each AI session gets its context each time it starts, restarts, is cleared or is compacted:
  # the communication style guide, its tools and its task. The TechLead gets its newest hand-off and the line that
  # names `to_do`, an Engineer gets its first prompt with its Card, and a subagent gets the guide.
  #
  # The steps run the real Claude Code sessions with their stand-ins (test/support/claude_code_test_setup.ex), and the
  # real hooks of their settings, as Claude Code runs them, with the hook input on stdin, against a real server of the
  # Endpoint (test/support/hook_server.ex). The test GitHost gives a stand-in of the guide: Conductor keeps no copy of a
  # shared guide (test/support/shared_guides.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, put the stand-ins first on the PATH of the whole VM, and the
  # StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-81.feature"

  import Conductor.Test.APIRequests, only: [as: 3, mcp: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Column
  alias Conductor.Inputs.API.Tools
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Test.HookServer
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @moduletag :tmp_dir

  @guide "# Communication Style Guide\n\nWrite so that a reader grasps the point fast and makes a good decision."

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    start_supervised!(Fake)
    setup = TestSetup.setup(tmp)
    :ok = Fake.put_file("guides", "communication-style-guide.md", @guide)
    server = start_supervised!(HookServer)
    config = Application.fetch_env!(:conductor, ClaudeCode)
    handoffs = Application.get_env(:conductor, :tech_lead_handoffs)

    on_exit(fn -> Application.put_env(:conductor, :tech_lead_handoffs, handoffs) end)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.put(config, :api_urls, [HookServer.url(server)])
    )

    {:ok, setup}
  end

  # Scenario: The TechLead gets its hand-off after a /clear

  defgiven ~r/^a hand-off folder with three hand-offs\z/, _, %{tmp_dir: tmp} do
    folder = Path.join(tmp, "handoffs")
    File.mkdir_p!(folder)
    Application.put_env(:conductor, :tech_lead_handoffs, folder)

    # The newest by its last change, not by its name: the name sort would pick the last one.
    times = [
      {"2026-12-05-tech-lead.md", 1},
      {"2026-12-07-tech-lead.md", 3},
      {"2026-12-09-tech-lead.md", 2}
    ]

    for {name, day} <- times do
      path = Path.join(folder, name)
      File.write!(path, "The hand-off of day #{day}.")
      File.touch!(path, {{2026, 12, day}, {12, 0, 0}})
    end

    {:ok, %{newest: Path.join(folder, "2026-12-07-tech-lead.md"), tech_lead: tech_lead()}}
  end

  defwhen ~r/^the SessionStart hook of the TechLead runs with the source clear\z/,
          _,
          %{tech_lead: tech_lead} do
    {:ok, %{texts: [start(tech_lead, "clear"), start(tech_lead, "compact")]}}
  end

  defthen ~r/^the text names the newest hand-off of the folder, the communication style guide, and the line "Call to_do first"\z/,
          _,
          %{texts: texts, newest: newest} do
    for text <- texts do
      assert text =~ newest
      refute text =~ "2026-12-09-tech-lead.md"
      assert text =~ @guide
      assert text =~ "Call `to_do` first"
      assert String.length(text) < 9_500
    end
  end

  # Scenario: An Engineer gets its Card after a /clear or a compaction

  defgiven ~r/^an Engineer of a Card in Build\z/, _, %{card: card} do
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    assert AISession.start(card, [], nil) == :ok
    {:ok, %{engineer: engineer(card)}}
  end

  defwhen ~r/^the SessionStart hook of the Engineer runs with the source clear, and again with the source compact\z/,
          _,
          %{engineer: engineer} do
    {:ok, %{texts: [start(engineer, "clear"), start(engineer, "compact")]}}
  end

  defthen ~r/^each text holds the first prompt of the Engineer with its Card, and the communication style guide\z/,
          _,
          %{texts: texts, card: card} do
    [_repo, number] = String.split(card, "#")
    first = Conductor.Prompts.fill("engineer/first", card: card, number: number)

    for text <- texts do
      assert text =~ first
      assert text =~ @guide
      assert String.length(text) < 9_500
    end
  end

  # Scenario: A subagent gets the communication guide

  defgiven ~r/^a TechLead session and an Engineer session\z/, _, %{card: card} do
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    assert AISession.start(card, [], nil) == :ok
    {:ok, %{sessions: [tech_lead(), engineer(card)]}}
  end

  defwhen ~r/^either starts a subagent\z/, _, %{sessions: sessions} do
    input = %{"agent_id" => "a1", "agent_type" => "Explore", "session_id" => "s1"}

    {:ok,
     %{hooks: for(session <- sessions, do: HookServer.run_hook(session, input, "SubagentStart"))}}
  end

  defthen ~r/^the SubagentStart hook gives the subagent the communication style guide\z/,
          _,
          %{hooks: hooks} do
    for {out, 0} <- hooks do
      assert %{
               "hookSpecificOutput" => %{
                 "hookEventName" => "SubagentStart",
                 "additionalContext" => text
               }
             } = Jason.decode!(out)

      assert text =~ @guide
    end

    assert length(hooks) == 2
  end

  # Scenario: The tool list comes from one place

  defgiven ~r/^the TechLead's Scope\z/, _, _state do
    {:ok, %{scope: Scope.for_account(Scope.tech_lead_account(), :tech_lead)}}
  end

  defwhen ~r/^the session lists its MCP tools\z/, _, _state do
    conn = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())
    tools = json_response(mcp(conn, "tools/list", %{}), 200)["result"]["tools"]
    {:ok, %{names: for(%{"name" => name} <- tools, do: name)}}
  end

  defthen ~r/^the list is the tools that the Authorizer allows the Scope, as `Conductor.Inputs.API.Tools.list\/1` gives them\z/,
          _,
          %{names: names, scope: scope} do
    listed = for tool <- Tools.list(scope), do: tool.name
    assert names == listed
    assert "to_do" in names and "restart_tech_lead" in names

    for tool <- Tools.list(scope),
        do: assert(Conductor.Authorizer.authorize(scope, tool.action) == :ok)
  end

  # The TechLead's session: its settings, as the ClaudeCode Adapter writes them, and its folder.
  defp tech_lead do
    :ok = Tokens.write_tech_lead()
    :ok = ClaudeCode.write_settings(:tech_lead, [], [])
    dir = Place.dir(:tech_lead)
    %{settings: settings(dir), dir: dir}
  end

  # The Engineer's clone is in the home of its Card's Linux user (conductor#107).
  defp engineer(card) do
    dir = Place.dir(card)
    %{settings: settings(dir), dir: dir}
  end

  defp settings(dir),
    do: dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()

  # The context of the SessionStart hook of `session` with `source`, as Claude Code reads it.
  defp start(session, source) do
    input = %{"session_id" => "s-#{source}", "source" => source, "cwd" => session.dir}
    {out, 0} = HookServer.run_hook(session, input, "SessionStart")

    assert %{
             "hookSpecificOutput" => %{
               "hookEventName" => "SessionStart",
               "additionalContext" => text
             }
           } = Jason.decode!(out)

    text
  end
end
