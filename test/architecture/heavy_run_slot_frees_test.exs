defmodule Conductor.Architecture.HeavyRunSlotFreesTest do
  @moduledoc """
  An Engineer never waits forever for a heavy-run slot (conductor#456; guides/architecture/capacity.md, "The Engineers
  share the cores"): a slot frees when its run ends or dies. The slot is an OS file lock (`flock`) that the run holds
  on its open file, so the kernel frees it with the run's last open copy of the file. No count in memory or in a file
  can go stale when a run is killed.

  The test runs the script of the shims, `priv/adapters/claude_code/heavy_run.sh`, as a shim runs it, with an API
  address that refuses each connection: the script then takes the start values, 3 heavy runs at once. In place of the
  real `mix`, it finds a stand-in that holds its slot until the test kills it.
  """
  use ExUnit.Case, async: true

  @moduletag :tmp_dir

  @script "priv/adapters/claude_code/heavy_run.sh"

  # The longest wait in milliseconds for a run to print a line: a waiting run looks for a free slot each second.
  @wait 15_000

  setup %{tmp_dir: tmp} do
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    mix = Path.join(bin, "mix")
    File.write!(mix, "#!/bin/sh\necho \"started $CONDUCTOR_HEAVY_SLOT\"\nexec sleep 600\n")
    File.chmod!(mix, 0o755)
    %{bin: bin, slots: Path.join(tmp, "slots")}
  end

  test "a run that is killed frees its slot, and a waiting run takes it", state do
    holders = for _run <- 1..3, do: precommit(state)
    slots = for port <- holders, do: started(port)
    assert Enum.sort(slots) == ["1", "2", "3"]

    waiting = precommit(state)
    assert_receive {^waiting, {:data, "waiting for a heavy-run slot\n"}}, @wait

    [{slot, holder} | others] = Enum.zip(slots, holders)
    kill(holder)
    assert_receive {^holder, {:exit_status, 137}}, @wait
    assert started(waiting) == slot

    Enum.each([waiting | Enum.map(others, &elem(&1, 1))], &kill/1)
  end

  test "the script takes each slot with flock, and keeps no count" do
    script = File.read!(@script)
    assert script =~ "flock -n 9"
    refute script =~ ~r/>\s*"?\$slots_dir/
  end

  # Runs `mix precommit` through the script, as the shim of an Engineer runs it, in its own OS process.
  defp precommit(state) do
    args = [
      "mix",
      Path.join(state.bin, "no-shim"),
      state.slots,
      Path.join(state.bin, "no-token"),
      "1",
      "http://127.0.0.1:1",
      "--",
      "precommit"
    ]

    Port.open({:spawn_executable, Path.expand(@script)}, [
      :binary,
      :exit_status,
      :stderr_to_stdout,
      args: args,
      env: [{~c"PATH", String.to_charlist(state.bin <> ":" <> System.get_env("PATH"))}]
    ])
  end

  # The shell's own `kill`: the CI image has no `kill` program.
  defp kill(port) do
    {:os_pid, pid} = Port.info(port, :os_pid)
    System.cmd("sh", ["-c", ~S(kill -KILL "$1"), "sh", to_string(pid)])
  end

  # The slot that the run of `port` holds, from its line "started <slot>".
  defp started(port) do
    receive do
      {^port, {:data, "started " <> slot}} -> String.trim(slot)
    after
      @wait -> flunk("the run did not start")
    end
  end
end
