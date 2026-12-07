defmodule Conductor.Features.Conductor291Test do
  # dendral/conductor#291: Conductor starts the TechLead when no tech-lead session runs, and restarts it from its
  # hand-off, with the AI Session Adapter that starts each Engineer. The steps run the real Claude Code module with its
  # stand-ins (test/support/claude_code_test_setup.ex): the stand-in tmux records each call and keeps the list of
  # sessions. "Conductor checks its sessions" is one pass of the Engineers Sensor; ObanUniqueJob then runs the Commands
  # that the pass picked. The TechLead sends its restart through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the tools in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and restarts the StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-291.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Runtime.StateKeeper
  alias Conductor.SecondFakeAISession
  alias Conductor.Test.APIRequests
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint
  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    setup = TestSetup.setup(tmp)
    handoffs = Path.join(tmp, "handoffs")

    # The test config starts no TechLead, so the Engineers Sensor of every other test starts none; this test turns
    # the start on, as a workstation with no TECH_LEAD has it.
    keys = [:tech_lead, :tech_lead_tool, :tech_lead_handoffs]
    old = for key <- keys, do: {key, Application.get_env(:conductor, key)}
    Application.put_env(:conductor, :tech_lead, true)
    Application.put_env(:conductor, :tech_lead_tool, nil)
    Application.put_env(:conductor, :tech_lead_handoffs, handoffs)
    # Claude Code quits after "/exit", as it does on the workstation (conductor#58).
    System.put_env("FAKE_TMUX_QUITS", "1")

    on_exit(fn ->
      for {key, value} <- old, do: Application.put_env(:conductor, key, value)
      System.delete_env("FAKE_TMUX_QUITS")
    end)

    # Each scenario starts with a new StateKeeper, as after a start of Conductor: it has seen no TechLead yet.
    restart_state_keeper()

    {:ok,
     Map.merge(setup, %{
       conn: build_conn(),
       handoffs: handoffs,
       tech_lead_dir: Path.join(setup.folder, "tech-lead")
     })}
  end

  # Scenario: Conductor starts the TechLead when none runs

  defgiven ~r/^Conductor runs, the config names an AI Coding Tool, and no tech-lead session runs\z/,
           _,
           %{handoffs: handoffs} do
    older = handoff(handoffs, "2026-12-04-handoff.md", {{2026, 12, 4}, {10, 0, 0}})
    newer = handoff(handoffs, "2026-12-05-handoff.md", {{2026, 12, 5}, {10, 0, 0}})
    refute AISession.tech_lead_running?()
    {:ok, %{older: older, newer: newer}}
  end

  defwhen ~r/^Conductor checks its sessions\z/, _, _ do
    check_sessions()
    :ok
  end

  defthen ~r/^it starts the tech-lead session on that tool\z/, _, %{tmux_log: log} = state do
    assert [start] = tech_lead_starts(log)
    assert start =~ " -c #{state.tech_lead_dir} "
    assert start =~ " claude --name tech-lead "
    assert AISession.tech_lead_running?()
    {:ok, %{start: start}}
  end

  defthen ~r/^its first prompt names the newest hand-off\z/,
          _,
          %{start: start, older: older, newer: newer} do
    assert start =~ newer
    refute start =~ older
  end

  # Scenario: The TechLead restarts from its hand-off

  defgiven ~r/^the tech-lead session runs\z/, _, %{tmux_log: log} do
    check_sessions()
    assert [_start] = tech_lead_starts(log)
    assert AISession.tech_lead_running?()
    :ok
  end

  defwhen ~r/^the TechLead sends restart_tech_lead with the path of a new hand-off\z/,
          _,
          %{conn: conn, handoffs: handoffs, tmux_log: log} do
    :ok = APIRequests.clock_fact()
    path = handoff(handoffs, "2026-12-06-handoff.md", {{2026, 12, 6}, {10, 0, 0}})
    File.write!(log, "")
    tech_lead = as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())

    reply =
      tech_lead
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> post("/api/commands/restart_tech_lead", Jason.encode!(%{handoff: path}))

    Oban.drain_queue(queue: :default)
    {:ok, %{reply: reply, handoff: path}}
  end

  defthen ~r/^Conductor ends the session and starts it again\z/,
          _,
          %{reply: reply, tmux_log: log} do
    assert %{"kept" => "restart_tech_lead"} = json_response(reply, 202)
    calls = String.split(File.read!(log), "\n", trim: true)

    # The TechLead quits the way a person quits, then starts again.
    assert Enum.find_index(calls, &(&1 == "send-keys -t =tech-lead: -l /exit")) <
             Enum.find_index(calls, &String.starts_with?(&1, "new-session -d -s tech-lead "))

    assert [start] = tech_lead_starts(log)
    assert AISession.tech_lead_running?()
    {:ok, %{start: start}}
  end

  defthen ~r/^its first prompt names that hand-off\z/, _, %{start: start, handoff: path} do
    assert start =~ path
  end

  # Scenario: The TechLead runs on the tool of the config

  defgiven ~r/^the config names a second AI Coding Tool for the TechLead\z/, _, _ do
    start_supervised!(SecondFakeAISession)
    tools = Application.fetch_env!(:conductor, :ai_session_tools)

    Application.put_env(
      :conductor,
      :ai_session_tools,
      Map.put(tools, "second", SecondFakeAISession)
    )

    Application.put_env(:conductor, :tech_lead_tool, "second")
    :ok
  end

  defwhen ~r/^Conductor starts the TechLead\z/, _, _ do
    check_sessions()
    :ok
  end

  defthen ~r/^the tech-lead session runs on that tool\z/, _, %{tmux_log: log} do
    assert SecondFakeAISession.restarts() == [{:tech_lead, nil}]
    assert SecondFakeAISession.running?(:tech_lead)
    assert tech_lead_starts(log) == []
  end

  # Scenario: A restart of Conductor leaves the TechLead running

  defwhen ~r/^Conductor restarts\z/, _, %{tmux_log: log} do
    File.write!(log, "")
    restart_state_keeper()
    check_sessions()
    :ok
  end

  defthen ~r/^the same tech-lead session still runs, and Conductor starts no second one\z/,
          _,
          %{tmux_log: log, sessions: sessions} do
    assert AISession.tech_lead_running?()
    assert tech_lead_starts(log) == []
    refute File.read!(log) =~ "send-keys -t =tech-lead:"
    assert Enum.count(String.split(File.read!(sessions), "\n"), &(&1 == "tech-lead")) == 1
  end

  # Scenario: TECH_LEAD=off starts no TechLead

  defgiven ~r/^TECH_LEAD is off and no tech-lead session runs\z/, _, _ do
    Application.put_env(:conductor, :tech_lead, false)
    refute AISession.tech_lead_running?()
    :ok
  end

  defthen ~r/^it starts no tech-lead session\z/, _, %{tmux_log: log} do
    assert tech_lead_starts(log) == []
    refute AISession.tech_lead_running?()
  end

  # Scenario: A new install's TechLead introduces itself

  defgiven ~r/^a new install with no hand-off\z/, _, %{handoffs: handoffs} do
    refute File.exists?(handoffs)
    :ok
  end

  defthen ~r/^its first prompt asks it to introduce itself to the Owner\z/, _, %{tmux_log: log} do
    assert [start] = tech_lead_starts(log)
    assert start =~ "introduce yourself to the Owner"
    {:ok, %{start: start}}
  end

  defthen ~r/^the session has Remote Control under the name tech-lead\z/, _, %{start: start} do
    assert start =~ " --remote-control tech-lead "
  end

  # One pass of the Engineers Sensor, then each Command that it picked.
  defp check_sessions do
    :ok = Engineers.read_all()
    Oban.drain_queue(queue: :default)
  end

  defp restart_state_keeper do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok = APIRequests.clock_fact()
  end

  defp tech_lead_starts(log),
    do:
      log
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.filter(&String.starts_with?(&1, "new-session -d -s tech-lead "))

  defp handoff(folder, name, time) do
    path = Path.join(folder, name)
    File.mkdir_p!(folder)
    File.write!(path, "# Hand-off\n")
    File.touch!(path, time)
    path
  end
end
