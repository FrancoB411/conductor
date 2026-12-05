defmodule Conductor.Features.Conductor110Test do
  # dendral/conductor#110: the server log of a copy rotates at a fixed size. A Deploy starts the stand-in server of the
  # scenario in Green, in a Deploy home in a temporary folder (test/support/deploy_world.ex), with a log size of
  # 1,000 bytes.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test changes the Deploy config.
  use Cabbage.Feature, async: false, file: "conductor-110.feature"

  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Standby

  @size 1_000

  setup do
    tmp = Path.join(System.tmp_dir!(), "conductor-110-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    # The prod size, before the test changes the config.
    {:ok, %{tmp: tmp, prod_size: Copy.config(:log_bytes)}}
  end

  # The server fills its log up to 1,000 bytes with one line, after the build output that the log holds. Then it waits
  # for the file GO in its folder, and writes one more line.
  @server """
  echo $$ > ../green.pid
  fill=$((#{@size} - $(wc -c < ../build-green.log) - 1))
  printf "%0${fill}d\\n" 0
  while [ ! -e GO ]; do sleep 0.05; done
  echo one more line
  exec sleep 30
  """

  defgiven ~r/^a copy whose server log reaches the size limit\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    DeployWorld.configure(world, "blue", server: ["sh", "-c", @server], log_bytes: @size)
    b = DeployWorld.commit(world, "b.txt")
    assert {:ok, pid} = Standby.start("green", b, fn -> false end)
    on_exit(fn -> Conductor.Adapters.Shell.stop(pid) end)
    log = Copy.build_log("green")

    # The build output and the line of the server: the log reaches its size, and has not rotated.
    DeployWorld.eventually(fn -> File.stat!(log).size == @size end, "the log is not full")
    refute File.exists?(Copy.old_build_log("green"))
    {:ok, %{world: world, log: log}}
  end

  defwhen ~r/^the copy writes one more line\z/, _, %{world: world} do
    File.write!(Path.join([world.home, "green", "GO"]), "")
    {:ok, %{}}
  end

  defthen ~r/^the log rotates, and the total log size stays under the bound in capacity\.md\z/,
          _,
          %{
            log: log,
            prod_size: prod_size
          } do
    DeployWorld.eventually(
      fn -> File.read(log) == {:ok, "one more line\n"} end,
      "the log did not rotate"
    )

    old = Copy.old_build_log("green")
    assert File.read!(old) =~ "Deploy of "
    assert File.stat!(log).size + File.stat!(old).size <= 2 * @size

    # capacity.md states the bound of the prod size: two logs of each copy, for two copies.
    capacity = File.read!("guides/architecture/capacity.md")
    assert capacity =~ "#{div(4 * prod_size, 1_000_000)} MB"
  end
end
