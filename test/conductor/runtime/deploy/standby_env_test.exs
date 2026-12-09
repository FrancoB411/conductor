defmodule Conductor.Runtime.Deploy.StandbyEnvTest do
  @moduledoc """
  Each copy is built and run from its own folder (guides/architecture/ui-and-operations.md, section 4, conductor#374):
  the env that Standby gives to the build steps of the free copy unsets each RELEASE_ variable of this copy. Else the
  release script of the new copy boots with the sys.config of this copy, and a config change reaches the live app one
  Deploy late. The stand-in build step (test/fixtures/shell/deploy/build) writes its folder and each RELEASE_ variable
  it got to <home>/<copy>.build-release.
  """

  # Not async: the test sets RELEASE_ variables of the OS process and changes the Deploy config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Standby

  @moduletag :tmp_dir

  test "a running copy's RELEASE_SYS_CONFIG and RELEASE_TMP keep no value in the build of the standby",
       %{tmp_dir: tmp} do
    world = DeployWorld.home(tmp)

    DeployWorld.boot_release(world, "blue", %{
      "RELEASE_SYS_CONFIG" => "/blue/releases/0.1.0/sys",
      "RELEASE_TMP" => "/blue/tmp"
    })

    release_env = Application.fetch_env!(:conductor, Deploy)[:release_env]
    assert "RELEASE_SYS_CONFIG" in release_env and "RELEASE_TMP" in release_env

    {:ok, pid} = Standby.start("green", world.a, fn -> false end)
    Shell.stop(pid)

    got = world.home |> Path.join("green.build-release") |> File.read!()
    refute got =~ "RELEASE_SYS_CONFIG="
    refute got =~ "RELEASE_TMP="
  end
end
