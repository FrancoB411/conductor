defmodule Conductor.Features.Conductor445Test do
  # dendral/conductor#445: three tests raced a child process or a time limit, and failed CI at random on a loaded
  # runner. Each scenario puts the slow part of a loaded runner in place, then runs the part of the test that raced:
  # - the review timeout test (test/conductor/adapters/reviewer/claude_code_test.exs) with its limits
  #   (Conductor.Test.ReviewTimeout) and its stand-in for `claude` (test/fixtures/reviewer/claude), which ignores TERM
  #   only 3 s after it started;
  # - the child of the old-session test (test/conductor/start_test.exs, Conductor.Test.OldSession);
  # - the start hook of the test of conductor#310 (test/features/conductor_310_test.exs), with its give-up time
  #   (Conductor.Test.HookServer.hook_secs/0) and an API that answers after 4 s.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps change the app's config and the environment of the stand-in.
  use Cabbage.Feature, async: false, file: "conductor-445.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.Reviewer.ClaudeCode, as: Reviewer
  alias Conductor.BoardActions
  alias Conductor.Test.HookServer
  alias Conductor.Test.OldSession
  alias Conductor.Test.ReviewTimeout

  # The first words of the homework rule in priv/prompts/tech_lead/session_start.md.
  @homework "Do your homework before you propose a fix."

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    reviewer = Application.fetch_env!(:conductor, Reviewer)
    session = Application.fetch_env!(:conductor, ClaudeCode)
    program = Application.fetch_env!(:conductor, :ai_tool_program)
    tmp = Path.join(System.tmp_dir!(), "conductor-445-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)

    on_exit(fn ->
      Application.put_env(:conductor, Reviewer, reviewer)
      Application.put_env(:conductor, ClaudeCode, session)
      Application.put_env(:conductor, :ai_tool_program, program)

      for name <- ~w(FAKE_REVIEW_START_SECS FAKE_REVIEW_IGNORE_TERM FAKE_REVIEW_SLEEP),
          do: System.delete_env(name)

      File.rm_rf!(tmp)
    end)

    {:ok, %{tmp: tmp}}
  end

  # Scenario: The stand-in reviewer ignores TERM before TERM comes

  defgiven ~r/^a runner that needs 3 s to start the stand-in reviewer\z/, _, _state do
    config = Application.fetch_env!(:conductor, Reviewer)
    stand_in = Path.expand("test/fixtures/reviewer/claude")
    Application.put_env(:conductor, Reviewer, Keyword.merge(config, ReviewTimeout.settings()))
    Application.put_env(:conductor, :ai_tool_program, stand_in)
    System.put_env("FAKE_REVIEW_START_SECS", "3")
    System.put_env("FAKE_REVIEW_IGNORE_TERM", "1")
    System.put_env("FAKE_REVIEW_SLEEP", "30")
    :ok
  end

  defwhen ~r/^the review timeout test runs\z/, _, _state do
    {micros, result} = :timer.tc(fn -> Reviewer.review("conductor#445", "prompt", "ask") end)
    {:ok, %{micros: micros, result: result}}
  end

  defthen ~r/^KILL ends the call after the grace time\z/, _, %{micros: micros} do
    # A call that TERM ended takes about the limit, 5 s; KILL comes after the grace time.
    assert micros > ReviewTimeout.killed_after_micros()
  end

  # Scenario: The old-session test reads a live process number

  defgiven ~r/^a child process that exits only after the test has read its number\z/, _, _state do
    {port, pid} = OldSession.child_that_waits()
    {:ok, %{port: port, pid: pid}}
  end

  defwhen ~r/^the old-session test runs\z/, _, %{port: port, pid: pid} do
    # The start of Conductor reads /proc/<pid> to see whether a process of the old session lives.
    alive = File.exists?("/proc/#{pid}")
    OldSession.end_child(port)
    {:ok, %{alive: alive}}
  end

  defthen ~r/^it reads the number and the child exits 0\z/, _, %{pid: pid, alive: alive} do
    assert is_integer(pid) and pid > 0
    assert alive
  end

  # Scenario: The start text test waits for a slow API

  defgiven ~r/^an API that answers the SessionStart hook after 4 s\z/, _, %{tmp: tmp} do
    :ok = Conductor.Test.APIRequests.clock_fact()
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    Twin.commit_file("guides", "communication-style-guide.md", "# Communication Style Guide\n")
    server = start_supervised!({HookServer, delay_ms: 4_000})
    # The give-up time of the test of conductor#310.
    tech_lead =
      TestSetup.tech_lead_hooks(
        tmp,
        HookServer.url(server),
        HookServer.hook_secs(),
        &write_settings/0
      )

    {:ok, %{tech_lead: tech_lead}}
  end

  defwhen ~r/^the start text test of conductor#310 runs\z/, _, %{tech_lead: tech_lead} do
    input = %{"session_id" => "s-445", "source" => "startup", "cwd" => tech_lead.dir}

    {micros, hook} =
      :timer.tc(fn -> HookServer.run_hook(tech_lead, input, "SessionStart") end)

    {:ok, %{hook: hook, micros: micros}}
  end

  defthen ~r/^the hook prints the start text\z/, _, %{hook: {out, status}} do
    assert status == 0
    assert out != "", "the SessionStart hook printed nothing: it gave up on the API"

    assert %{"hookSpecificOutput" => %{"additionalContext" => @homework <> _rest}} =
             Jason.decode!(out)
  end

  # The last step of each scenario: the assertion of the test that raced.
  defthen ~r/^the test passes\z/, _, state do
    passes(state)
    :ok
  end

  # The review timeout test: the call gives a timeout.
  defp passes(%{result: result}), do: assert(result == {:error, :timeout})

  # The old-session test: the child that exited is gone from /proc, so the start sees no old process.
  defp passes(%{pid: pid}), do: refute(File.exists?("/proc/#{pid}"))

  # The start text test: the answer came after the API's 4 s, so the hook waited for it.
  defp passes(%{hook: _hook, micros: micros}), do: assert(micros >= 4_000_000)

  # The settings of the TechLead's session, written by the ClaudeCode Adapter.
  defp write_settings, do: ClaudeCode.write_settings(:tech_lead, [], [])
end
