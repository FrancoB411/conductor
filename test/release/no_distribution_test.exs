defmodule Conductor.Release.NoDistributionTest do
  @moduledoc """
  Boundary rule 10 (guides/architecture/boundary.md, "How Conductor Keeps the Rules"): Conductor runs with no Erlang
  distribution (conductor#312). `mix release` copies `rel/env.sh.eex` into the release, and `bin/conductor` sources it
  before each start, so each copy starts with no node name. Then the standby of a Deploy never clashes with the node
  name of the working copy. The test reads the file and builds no release.
  """
  use ExUnit.Case, async: true

  @env_sh "rel/env.sh.eex"

  test "the release turns Erlang distribution off" do
    assert File.exists?(@env_sh),
           "#{@env_sh} is missing, so each copy of Conductor starts Erlang distribution"

    lines = @env_sh |> File.read!() |> String.split("\n") |> Enum.map(&String.trim/1)

    assert "export RELEASE_DISTRIBUTION=none" in lines,
           "#{@env_sh} does not export RELEASE_DISTRIBUTION=none, so each copy of Conductor starts Erlang distribution"
  end
end
