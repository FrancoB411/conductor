defmodule Conductor.Features.Conductor374Test do
  # dendral/conductor#374: a new copy starts with its own release settings. Blue runs as a release, so its env holds
  # the RELEASE_ variables of its release script, such as RELEASE_SYS_CONFIG, which names the sys.config of Blue's
  # folder. The Deploy runs Standby.start on a Deploy home in a temporary folder (test/support/deploy_world.ex). The
  # stand-in build step and server (test/fixtures/shell/deploy/) write their folder and each RELEASE_ variable they
  # get to <home>/<copy>.build-release and <home>/<copy>.server-release.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.

  # Not async: the test sets RELEASE_ variables of the OS process and changes the Deploy config.
  use Cabbage.Feature, async: false, file: "conductor-374.feature"

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy.Standby

  @moduletag :tmp_dir

  defgiven ~r/^Blue runs and a merged commit changes a build step in config\z/, _, %{tmp_dir: tmp} do
    world = DeployWorld.home(tmp)
    release = Path.join(world.home, "blue/_build/prod/rel/conductor")

    DeployWorld.boot_release(world, "blue", %{
      "RELEASE_ROOT" => release,
      "RELEASE_SYS_CONFIG" => Path.join(release, "releases/0.1.0/sys"),
      "RELEASE_TMP" => Path.join(release, "tmp")
    })

    File.mkdir_p!(Path.join(world.work, "config"))
    {:ok, %{world: world, commit: DeployWorld.commit(world, "config/config.exs")}}
  end

  defwhen ~r/^Conductor deploys that commit to Green\z/, _, ctx do
    {:ok, pid} = Standby.start("green", ctx.commit, fn -> false end)
    assert :ok = Standby.smoke("green", ctx.commit, pid, fn -> false end)
    Shell.stop(pid)

    read =
      &(ctx.world.home
        |> Path.join("green.#{&1}-release")
        |> File.read!()
        |> String.split("\n", trim: true))

    {:ok, %{build: read.("build"), server: read.("server")}}
  end

  defthen ~r/^Green's build steps and server use Green's own config\z/, _, ctx do
    green = Path.join(ctx.world.home, "green")
    assert Shell.head(green) == {:ok, ctx.commit}
    assert hd(ctx.build) == green
    assert hd(ctx.server) == green
  end

  defthen ~r/^no RELEASE_ variable of Blue reaches Green's build steps or server\z/, _, ctx do
    assert tl(ctx.build) == []
    assert tl(ctx.server) == []
  end
end
