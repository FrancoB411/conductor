defmodule Conductor.Features.Conductor312Test do
  # dendral/conductor#312: each copy of Conductor runs with no Erlang distribution (boundary rule 10), so the standby of
  # a Deploy no longer exits at its start because the working copy holds the node name. The steps build one small real
  # release with Conductor's release templates (`rel/`, where `rel/env.sh.eex` turns distribution off) and start it
  # with `bin/<release> start`, as `config/config.exs` starts a copy. A full Conductor release takes minutes to build,
  # so the release holds one small app: at its start it writes whether its node is alive. Blue and Green are two
  # folders of that release, as the two worktrees of a Deploy are. The smoke test and the hand-over of the lock are the
  # real Lock and Deploy of `conductor_40_test.exs`; this test proves the part that failed: the start of the standby
  # beside the working copy.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: each copy is an OS process of its own, and the build runs `mix release`.
  use Cabbage.Feature, async: false, file: "conductor-312.feature"

  alias Conductor.DeployWorld

  # One build for both scenarios: `mix release` of the small app takes seconds.
  setup_all do
    tmp = Path.join(System.tmp_dir!(), "conductor-312-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(tmp) end)

    # A name of its own, so no other Erlang node on the machine holds it: only the two copies of this test clash.
    name = "conductor_312_#{System.unique_integer([:positive])}"
    {:ok, release: build_release(tmp, name), name: name, tmp: tmp}
  end

  # Scenario: The standby starts beside the working copy

  defgiven ~r/^the working copy runs\z/, _, world do
    blue = start_copy(world, "blue")
    await_start(blue)
    {:ok, %{blue: blue}}
  end

  defwhen ~r/^Conductor deploys a new master commit to the free copy\z/, _, world do
    {:ok, %{green: start_copy(world, "green")}}
  end

  defthen ~r/^the standby passes its smoke test and takes the lock\z/, _, %{
    blue: blue,
    green: green
  } do
    await_start(green)
    # The working copy still runs too: the standby did not take its place by force.
    assert running?(blue), "the working copy exited: #{output(blue)}"
  end

  # Scenario: Conductor runs with no Erlang distribution

  defgiven ~r/^the release that Conductor builds\z/, _, %{release: release} do
    assert File.exists?(Path.join(release, "releases"))
    :ok
  end

  defwhen ~r/^a copy of it starts\z/, _, world do
    copy = start_copy(world, "blue")
    await_start(copy)
    {:ok, %{copy: copy}}
  end

  defthen ~r/^it starts no Erlang distribution\z/, _, %{copy: copy} do
    assert File.read!(copy.mark) == "false nonode@nohost"
  end

  # The small app and its release, built with the templates of Conductor's `rel/` folder.
  defp build_release(tmp, name) do
    app = Path.join(tmp, "app")
    File.mkdir_p!(Path.join(app, "lib"))
    File.cp_r!("rel", Path.join(app, "rel"))

    File.write!(Path.join(app, "mix.exs"), """
    defmodule Copy312.MixProject do
      use Mix.Project

      def project do
        [app: :copy_312, version: "0.1.0", releases: [#{name}: [include_erts: true]]]
      end

      def application, do: [mod: {Copy312, []}]
    end
    """)

    # At its start, the app writes whether its node is alive, and its node name, to the file of COPY_MARK.
    File.write!(Path.join(app, "lib/copy_312.ex"), """
    defmodule Copy312 do
      use Application

      def start(_type, _args) do
        File.write!(System.fetch_env!("COPY_MARK"), "\#{Node.alive?()} \#{node()}")
        Supervisor.start_link([], strategy: :one_for_one)
      end
    end
    """)

    release = Path.join(tmp, "release")
    env = [{"MIX_ENV", "prod"}, {"MIX_BUILD_PATH", nil}, {"MIX_DEPS_PATH", nil}, {"MIX_EXS", nil}]
    args = ["release", "--overwrite", "--path", release]
    {out, status} = System.cmd("mix", args, cd: app, env: env, stderr_to_stdout: true)
    assert status == 0, "mix release failed:\n#{out}"
    release
  end

  # Starts a copy of the release in its own folder with `bin/<release> start`, and stops its OS process at the end.
  defp start_copy(%{release: release, name: name, tmp: tmp}, copy) do
    dir = Path.join(tmp, copy)
    File.rm_rf!(dir)
    File.cp_r!(release, dir)
    mark = Path.join(tmp, "#{copy}.mark")
    File.rm_rf!(mark)

    port =
      Port.open({:spawn_executable, Path.join([dir, "bin", name])}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: ["start"],
        env: [{~c"COPY_MARK", String.to_charlist(mark)}]
      ])

    {:os_pid, os_pid} = Port.info(port, :os_pid)
    # The `kill` builtin of sh: the CI image has no `kill` binary.
    on_exit(fn -> System.cmd("sh", ["-c", "kill -KILL #{os_pid}"], stderr_to_stdout: true) end)
    %{name: copy, port: port, mark: mark}
  end

  # Waits until the copy has started, and fails the test with its output when it exits first. The copy's `File.write!`
  # makes the mark file before it writes the text, so the wait is for the text, not for the file: a read between the
  # two gives "" (conductor#425 met it in CI).
  defp await_start(copy) do
    DeployWorld.eventually(
      fn -> marked?(copy) or not running?(copy) end,
      "#{copy.name} never started"
    )

    assert running?(copy), "#{copy.name} exited at its start: #{output(copy)}"
  end

  defp marked?(%{mark: mark}), do: match?({:ok, text} when text != "", File.read(mark))

  defp running?(%{port: port}) do
    receive do
      {^port, {:exit_status, status}} ->
        send(self(), {port, {:exit_status, status}})
        false
    after
      0 -> true
    end
  end

  defp output(%{port: port} = copy) do
    receive do
      {^port, {:data, data}} -> data <> output(copy)
    after
      0 -> ""
    end
  end
end
