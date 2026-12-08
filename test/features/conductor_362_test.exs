defmodule Conductor.Features.Conductor362Test do
  # dendral/conductor#362: the TechLead keeps one session through compaction. Claude Code compacts the TechLead's
  # context when it fills, and the SessionStart hook gives the TechLead its task again, with its newest hand-off
  # (conductor#81). No prompt of the TechLead tells it to restart before its context runs out: it restarts only for a
  # change of model or tool, or on the Owner's word.
  #
  # The steps run the real Claude Code module with its stand-ins (test/support/claude_code_test_setup.ex): the stand-in
  # tmux records each call and keeps the list of sessions. "A TechLead session that runs" is one pass of the Engineers
  # Sensor, as in conductor#291. The compaction is the real SessionStart hook of the TechLead's settings with the
  # source compact, as Claude Code runs it after a compaction, against a real server of the Endpoint
  # (test/support/hook_server.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config, put the stand-ins first on the PATH of the whole VM, and restart the
  # StateKeeper, a named process.
  use Cabbage.Feature, async: false, file: "conductor-362.feature"

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.Place
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.APIRequests
  alias Conductor.Test.HookServer
  alias Conductor.Tokens

  @moduletag :tmp_dir

  @guide "# Communication Style Guide\n\nWrite so that a reader grasps the point fast and makes a good decision."

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    setup = TestSetup.setup(tmp)
    :ok = Fake.put_file("guides", "communication-style-guide.md", @guide)
    server = start_supervised!(HookServer)
    handoffs = Path.join(tmp, "handoffs")

    # The test config starts no TechLead; this test turns the start on, as a workstation with no TECH_LEAD has it.
    keys = [:tech_lead, :tech_lead_tool, :tech_lead_handoffs, ClaudeCode]
    old = for key <- keys, do: {key, Application.get_env(:conductor, key)}
    Application.put_env(:conductor, :tech_lead, true)
    Application.put_env(:conductor, :tech_lead_tool, nil)
    Application.put_env(:conductor, :tech_lead_handoffs, handoffs)

    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.put(config, :api_urls, [HookServer.url(server)])
    )

    on_exit(fn -> for {key, value} <- old, do: Application.put_env(:conductor, key, value) end)

    # A new StateKeeper, as after a start of Conductor: it has seen no TechLead yet.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok = APIRequests.clock_fact()

    {:ok, Map.put(setup, :handoffs, handoffs)}
  end

  # Scenario: The TechLead's context fills

  defgiven ~r/^a TechLead session that runs\z/, _, %{handoffs: handoffs, tmux_log: log} do
    File.mkdir_p!(handoffs)
    older = handoff(handoffs, "2026-12-07-handoff.md", {{2026, 12, 7}, {10, 0, 0}})
    newest = handoff(handoffs, "2026-12-08-handoff.md", {{2026, 12, 8}, {9, 0, 0}})

    :ok = Engineers.read_all()
    Oban.drain_queue(queue: :default)
    assert [_start] = tech_lead_starts(log)
    assert AISession.tech_lead_running?()

    :ok = Tokens.write_tech_lead()
    :ok = ClaudeCode.write_settings(:tech_lead, [], [])
    dir = Path.expand(Place.dir(:tech_lead))
    settings = dir |> Path.join(".claude/settings.local.json") |> File.read!() |> Jason.decode!()

    {:ok, %{tech_lead: %{settings: settings, dir: dir}, older: older, newest: newest}}
  end

  defwhen ~r/^Claude Code compacts the TechLead's context\z/, _, %{tech_lead: tech_lead} do
    input = %{"session_id" => "s-compact", "source" => "compact", "cwd" => tech_lead.dir}
    {out, 0} = HookServer.run_hook(tech_lead, input, "SessionStart")

    assert %{
             "hookSpecificOutput" => %{
               "hookEventName" => "SessionStart",
               "additionalContext" => text
             }
           } = Jason.decode!(out)

    # Conductor runs each Command that the hook may have picked, so a restart would show in the tmux log.
    Oban.drain_queue(queue: :default)
    {:ok, %{text: text}}
  end

  defthen ~r/^the TechLead session still runs\z/, _, %{tmux_log: log} do
    assert AISession.tech_lead_running?()
    assert [_start] = tech_lead_starts(log)
    refute log |> File.read!() |> String.contains?("tech-lead /exit")
  end

  defthen ~r/^the TechLead gets the text of its session start, with its newest hand-off\z/,
          _,
          %{text: text, newest: newest, older: older} do
    assert text =~ newest
    refute text =~ older
    assert text =~ @guide
    assert text =~ "Call `to_do` first"
  end

  defthen ~r/^no prompt of the TechLead tells it to restart before its context runs out\z/,
          _,
          %{text: text} do
    prompts =
      Path.wildcard(Path.join(:code.priv_dir(:conductor), "prompts/tech_lead/*.md")) ++
        [Path.join(:code.priv_dir(:conductor), "prompts/tools/restart_tech_lead.md")]

    assert length(prompts) > 1

    for text <- [text | Enum.map(prompts, &File.read!/1)] do
      refute text =~ ~r/context runs out/i
    end
  end

  defp tech_lead_starts(log),
    do:
      log
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.filter(&String.starts_with?(&1, "new-session -d -s tech-lead "))

  defp handoff(folder, name, time) do
    path = Path.join(folder, name)
    File.write!(path, "# Hand-off\n")
    File.touch!(path, time)
    path
  end
end
