defmodule Conductor.Features.Conductor456Test do
  # dendral/conductor#456: the Engineers share the workstation's cores. Each start of an Engineer writes the shims
  # `mix` and `make` into `~/.local/bin` of its Card's Linux user, first on its PATH (`ClaudeCode.HeavyRun`). At each
  # run a shim reads the two Settings from the API with the Card's token, sets ERL_FLAGS to the Engineer's share of
  # schedulers, and a heavy run (`mix precommit`, `make baselines`, the browser tests) takes one of the slot files in
  # a shared folder with `flock` before it runs. The kernel frees the lock when the run ends or dies.
  # The steps start the real Claude Code Engineer with its stand-ins (test/support/claude_code_test_setup.ex), and run
  # the shim that the start wrote, against a real HTTP server of the API (`Conductor.Test.HookServer`). In place of the
  # real `mix`, the shim finds a stand-in later on the PATH: a real BEAM that prints its schedulers, or a run that
  # holds its slot until the step lets it end.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test names the Engineer in the app's config, puts the stand-ins first on the PATH of the whole VM,
  # and the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-456.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.Adapters.AISession.ClaudeCode.TestSetup
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.APIRequests
  alias Conductor.Test.HookServer

  @moduletag :tmp_dir

  # The longest wait in milliseconds for a run to print a line: a waiting run looks for a free slot each second.
  @wait 15_000

  # The CI runner and the workstation of the Card's Story.
  @runner_jobs 4
  @threads 14

  setup %{tmp_dir: tmp} = tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    paths = TestSetup.setup(tmp)
    server = start_supervised!(HookServer)
    slots = Path.join(tmp, "slots")
    config = Application.fetch_env!(:conductor, ClaudeCode)

    Application.put_env(
      :conductor,
      ClaudeCode,
      Keyword.merge(config, api_urls: [HookServer.url(server)], heavy_dir: slots)
    )

    # The token of the Engineer holds while its Card is in Build; the API reads the time of the last Clock Fact.
    :ok = StateKeeper.update(%Column{card: paths.card, column: "Build"})
    :ok = APIRequests.clock_fact()

    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    {:ok, Map.merge(paths, %{bin: bin, slots: slots, release: Path.join(tmp, "release")})}
  end

  # Scenario: Each test run takes its share

  defgiven ~r/^Conductor runs six Engineers on a machine with 14 threads\z/, _, %{card: card} do
    # One Engineer stands for the six: each one runs the same shim, and its share does not hang on the others.
    :ok = ClaudeCode.start(card, "Build the Card")
  end

  defwhen ~r/^an Engineer runs mix precommit\z/, _, state do
    # The stand-in mix is a real BEAM, which reads ERL_FLAGS as `mix` does.
    stand_in(state, ~S|exec elixir -e 'IO.puts(:erlang.system_info(:schedulers_online))'|)
    {:ok, %{schedulers: schedulers(state)}}
  end

  defthen ~r/^its BEAM runs with at most the configured schedulers \(4 by default\)\z/,
          _,
          state do
    assert state.schedulers == 4

    # The Owner saves another share, and the next run takes it, with no restart of the Engineer.
    {:ok, _settings} = StateKeeper.save_settings(%{"schedulers_per_engineer" => 2})
    assert schedulers(state) == 2
    :ok
  end

  # Scenario: Heavy runs take turns

  defgiven ~r/^the heavy-run limit is 3 and three Engineers run mix precommit\z/, _, state do
    {:ok, _settings} = StateKeeper.save_settings(%{"heavy_runs_at_once" => 3})
    :ok = ClaudeCode.start(state.card, "Build the Card")
    hold_until_released(state)
    holders = for _run <- 1..3, do: precommit(state)
    slots = for port <- holders, do: started(port)
    assert Enum.sort(slots) == ["1", "2", "3"]
    {:ok, %{holders: Enum.zip(slots, holders)}}
  end

  defwhen ~r/^a fourth Engineer starts mix precommit\z/, _, state do
    {:ok, %{fourth: precommit(state)}}
  end

  defthen ~r/^it waits for a free slot and says so in one line\z/, _, %{fourth: fourth} do
    assert_receive {^fourth, {:data, "waiting for a heavy-run slot\n"}}, @wait
    :ok
  end

  defthen ~r/^it starts when one of the three ends\z/, _, state do
    {slot, holder} = hd(state.holders)
    File.mkdir_p!(state.release)
    File.write!(Path.join(state.release, slot), "")
    assert_receive {^holder, {:exit_status, 0}}, @wait

    # The fourth run took the freed slot, and printed no second waiting line.
    assert started(state.fourth) == slot
    :ok
  end

  # Scenario: Each CI job takes its share

  defgiven ~r/^the CI runner runs 4 jobs at once on a machine with 14 threads\z/, _, _state do
    {:ok, %{jobs: ci_jobs()}}
  end

  defwhen ~r/^a CI job runs mix test\z/, _, %{jobs: jobs} do
    testing = for {name, env, runs} <- jobs, runs =~ "mix test", do: {name, env}
    assert testing != []

    # A real BEAM with the env of each job, which reads ERL_FLAGS as `mix test` does.
    {:ok,
     %{
       schedulers:
         for {name, env} <- testing do
           {out, 0} =
             System.cmd(
               "elixir",
               ["-e", "IO.puts(:erlang.system_info(:schedulers_online))"],
               env: [{"ERL_FLAGS", env["ERL_FLAGS"]}]
             )

           {name, out |> String.split() |> List.last() |> String.to_integer()}
         end
     }}
  end

  defthen ~r/^its BEAM runs with at most 3 schedulers\z/, _, %{schedulers: schedulers} do
    for {name, count} <- schedulers do
      assert count <= 3, "the job #{name} runs #{count} schedulers"
    end

    # So the runner's jobs at once fit the machine's threads.
    assert @runner_jobs * 3 <= @threads
    :ok
  end

  defthen ~r/^its Playwright run uses at most 2 workers\z/, _, _state do
    config = File.read!("test/visual/playwright.config.mjs")
    [workers] = Regex.run(~r/^\s*workers:\s*(\d+),/m, config, capture: :all_but_first)
    assert String.to_integer(workers) <= 2
    :ok
  end

  # Scenario: A run that dies frees its slot

  defgiven ~r/^an Engineer holds a heavy-run slot\z/, _, state do
    {:ok, _settings} = StateKeeper.save_settings(%{"heavy_runs_at_once" => 1})
    :ok = ClaudeCode.start(state.card, "Build the Card")
    hold_until_released(state)
    holder = precommit(state)
    assert started(holder) == "1"
    {:ok, %{holder: holder}}
  end

  defwhen ~r/^its run is killed\z/, _, %{holder: holder} do
    {:os_pid, pid} = Port.info(holder, :os_pid)
    # The shell's own `kill`: the CI image has no `kill` program.
    {_out, 0} = System.cmd("sh", ["-c", ~S(kill -KILL "$1"), "sh", to_string(pid)])
    assert_receive {^holder, {:exit_status, 137}}, @wait
    :ok
  end

  defthen ~r/^the slot is free again\z/, _, state do
    # The next run takes the only slot; no person and no Conductor pass freed it.
    assert started(precommit(state)) == "1"
    :ok
  end

  # The folder of the shims in the home of the Linux user of `card`.
  defp card_bin(card), do: Path.join(ClaudeCode.CardUser.home(card), ".local/bin")

  # Writes the stand-in `mix` with the shell text `body` into the stand-ins' folder of the test.
  defp stand_in(%{bin: bin}, body) do
    File.mkdir_p!(bin)
    path = Path.join(bin, "mix")
    File.write!(path, "#!/bin/sh\n" <> body <> "\n")
    File.chmod!(path, 0o755)
  end

  # A stand-in mix that prints the slot it holds, then holds it until the test writes the release file of that slot.
  defp hold_until_released(state) do
    stand_in(state, """
    echo "started $CONDUCTOR_HEAVY_SLOT"
    while [ ! -e "#{state.release}/$CONDUCTOR_HEAVY_SLOT" ]; do sleep 0.1; done
    """)
  end

  # The PATH of the Engineer: its shims first, then the stand-in mix, then the rest.
  defp path(state), do: Enum.join([card_bin(state.card), state.bin, System.get_env("PATH")], ":")

  # Runs the Engineer's `mix precommit` and gives the schedulers that its BEAM printed.
  defp schedulers(state) do
    {out, 0} =
      System.cmd(Path.join(card_bin(state.card), "mix"), ["precommit"],
        env: [{"PATH", path(state)}],
        stderr_to_stdout: true
      )

    out |> String.split() |> List.last() |> String.to_integer()
  end

  # Starts the Engineer's `mix precommit` in its own OS process, whose output comes to the test as messages.
  defp precommit(state) do
    Port.open({:spawn_executable, Path.join(card_bin(state.card), "mix")}, [
      :binary,
      :exit_status,
      :stderr_to_stdout,
      args: ["precommit"],
      env: [{~c"PATH", String.to_charlist(path(state))}]
    ])
  end

  # The slot that the run of `port` holds, from its line "started <slot>".
  defp started(port) do
    receive do
      {^port, {:data, "started " <> slot}} ->
        String.trim(slot)

      {^port, {:data, "waiting for a heavy-run slot\n"}} ->
        flunk("the run printed a second waiting line")
    after
      @wait -> flunk("the run did not start")
    end
  end

  # Each job of each CI workflow: its name, its env with the env of its workflow, and the text of its steps.
  defp ci_jobs do
    for path <- Path.wildcard(".gitea/workflows/*.yml"),
        workflow = YamlElixir.read_from_file!(path),
        {name, job} <- workflow["jobs"] do
      runs = for step <- job["steps"] || [], is_binary(step["run"]), do: step["run"]
      env = Map.merge(workflow["env"] || %{}, job["env"] || %{})
      {"#{Path.basename(path)} #{name}", env, Enum.join(runs, "\n")}
    end
  end
end
