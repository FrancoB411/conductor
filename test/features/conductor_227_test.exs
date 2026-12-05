defmodule Conductor.Features.Conductor227Test do
  # dendral/conductor#227: the build fails on a shell script that is not on the allowed list of the Owner
  # (config/shell-scripts.allowed). `mix test` runs this check, so `mix precommit` and CI both run it. The first
  # scenario runs the check on a git work tree in a temporary folder; the second runs it on this clone.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-227.feature"

  alias Conductor.ShellScripts

  @moduletag :tmp_dir

  # Scenario: A new shell script fails the build

  defgiven ~r/^a pull request that adds scripts\/new-step.sh\z/, _, %{tmp_dir: tmp} do
    {_out, 0} = System.cmd("git", ["init", "--quiet", tmp])
    ShellScripts.write!(tmp, "scripts/start.sh", "#!/bin/sh\necho start\n")
    ShellScripts.write!(tmp, "scripts/new-step.sh", "echo a new step\n")
    {:ok, %{dir: tmp}}
  end

  defgiven ~r/^the script is not on the allowed list\z/, _, %{dir: dir} do
    ShellScripts.write!(
      dir,
      ShellScripts.list(),
      "scripts/start.sh  # the bootstrap of make start\n"
    )

    {:ok, %{}}
  end

  defwhen ~r/^CI runs\z/, _, %{dir: dir} do
    {:ok, %{result: ShellScripts.check(dir)}}
  end

  defthen ~r/^the build fails and names the script and the allowed list\z/, _, %{result: result} do
    assert {:error, message} = result
    assert message =~ "scripts/new-step.sh"
    assert message =~ ShellScripts.list()
    refute message =~ "scripts/start.sh"
  end

  # Scenario: A listed script passes

  defgiven ~r/^a script that the Owner put on the allowed list\z/, _, _ do
    dir = File.cwd!()
    listed = ShellScripts.listed(dir)
    assert {:ok, _reason} = Map.fetch(listed, "scripts/start.sh")

    # rotate-log.sh stays, with its shortcut tag, until card 215 replaces it (the Owner's choice, conductor#227).
    assert listed["priv/adapters/shell/rotate-log.sh"] =~ "conductor#215"
    {:ok, %{dir: dir}}
  end

  defthen ~r/^the check passes\z/, _, %{result: result} do
    assert result == :ok
  end
end
