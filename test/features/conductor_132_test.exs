defmodule Conductor.Features.Conductor132Test do
  # dendral/conductor#132: the front door. The copy that holds the lock answers on port 4010, the status command names
  # the working copy, and the hook of each session asks only the front door. Each scenario has its own Deploy home in a
  # temporary folder (test/support/deploy_world.ex): the real Lock of Green runs in this VM, with a free port in place
  # of 4010, so no test takes the real port.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the tests change the Deploy config, and start the named Lock.
  use Cabbage.Feature, async: false, file: "conductor-132.feature"

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tmp = Path.join(System.tmp_dir!(), "conductor-132-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, %{tmp: tmp}}
  end

  # A port that no process holds now: the stand-in of 4010.
  defp free_port do
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(socket)
    :ok = :gen_tcp.close(socket)
    port
  end

  defp get(port),
    do: Req.get("http://127.0.0.1:#{port}/", retry: false, receive_timeout: 5_000)

  # Scenario: The front door leads to the working copy

  defgiven ~r/^Green holds the lock and Blue has stopped\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    port = free_port()
    # Blue holds the lock first: Green waits, and the front door stays shut.
    blue = DeployWorld.hold_lock(world, "blue", world.a)
    DeployWorld.configure(world, "green", front_door: port)
    # The front door of the app: Conductor.Application gives the Endpoint as its plug.
    start_supervised!(
      Deploy.Supervisor.child_spec(
        work: [],
        front_door_plug: ConductorWeb.Endpoint,
        stop: fn _code -> :ok end
      )
    )

    _ = Deploy.Lock.take()
    assert DeployWorld.lock_status() == :waiting
    assert {:error, %Req.TransportError{reason: :econnrefused}} = get(port)

    # Blue stops: the kernel frees the lock, and Green takes it.
    Shell.unlock(blue)
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Green holds no lock")
    assert DeployWorld.lock_line(world) == "green #{world.a}"
    {:ok, %{port: port}}
  end

  defwhen ~r/^a caller sends a request to port 4010\z/, _, %{port: port} do
    {:ok, %{answer: get(port)}}
  end

  defthen ~r/^Green answers it\z/, _, %{answer: answer} do
    # This VM is Green: its Endpoint answers on the front door.
    assert {:ok, %Req.Response{status: 200}} = answer

    # The production config names 4010 as the front door, and the hook of each session asks it alone.
    config = Config.Reader.read!("config/config.exs", env: :prod)
    assert config[:conductor][Deploy][:front_door] == 4010

    assert config[:conductor][Conductor.Adapters.AISession.ClaudeCode][:api_urls] == [
             "http://127.0.0.1:4010"
           ]
  end

  # Scenario: The status command names the working copy

  defgiven ~r/^Blue holds the lock\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    DeployWorld.configure(world, nil, front_door: 4010)
    _blue = DeployWorld.hold_lock(world, "blue", world.a)
    {:ok, %{world: world}}
  end

  defwhen ~r/^the Owner runs the status command\z/, _, _state do
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(Mix.Shell.IO) end)
    Mix.Tasks.Conductor.Status.run([])
    # Cabbage keeps the key :line for itself, so the step names the printed line :said.
    assert_received {:mix_shell, :info, [said]}
    {:ok, %{said: said}}
  end

  defthen ~r/^it names Blue, its port and its commit\z/, _, %{said: said, world: world} do
    assert said ==
             "status: Blue works on port 4011 at commit #{world.a}; the front door is port 4010"
  end
end
