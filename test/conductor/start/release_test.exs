defmodule Conductor.Start.ReleaseTest do
  # conductor#188: the start runs the build and the migration of the Deploy config. config/test.exs sets them to the
  # stand-ins of test/fixtures/shell/deploy/, so this test runs the real steps on a stand-in run copy.
  # Not async: one test changes the Deploy config.
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias Conductor.Start.Release

  @moduletag :tmp_dir

  defp run(fun, tmp), do: elem(run_with_output(fun, tmp), 0)

  # The result, and the output that the terminal of `make start` shows.
  defp run_with_output(fun, tmp) do
    test = self()
    output = capture_io(fn -> send(test, {:result, fun.(tmp, [{"CONDUCTOR_COPY", "blue"}])}) end)
    assert_received {:result, result}
    {result, output}
  end

  test "the build and the migration pass in a run copy that builds", %{tmp_dir: tmp} do
    assert :ok = run(&Release.build/2, tmp)
    assert :ok = run(&Release.migrate/2, tmp)
  end

  test "a build that fails names its step", %{tmp_dir: tmp} do
    File.touch!(Path.join(tmp, "BUILD_FAILS"))
    assert {:error, reason} = run(&Release.build/2, tmp)
    assert reason =~ ~r{deploy/build failed with exit 1\. Conductor does not start\.\z}
  end

  test "a migration that fails names its step", %{tmp_dir: tmp} do
    File.touch!(Path.join(tmp, "MIGRATE_FAILS"))
    assert {:error, reason} = run(&Release.migrate/2, tmp)
    assert reason =~ ~r{deploy/migrate failed with exit 1\. Conductor does not start\.\z}
  end

  # conductor#488: a migration that drops a table fails as any other migration: the Owner reads its step and its error.
  test "a migration that drops a table and fails names its step, and shows its error", %{
    tmp_dir: tmp
  } do
    File.write!(Path.join(tmp, "MIGRATE_FAILS"), "** (Exqlite.Error) no such table: burn_downs\n")
    assert {{:error, reason}, output} = run_with_output(&Release.migrate/2, tmp)
    assert reason =~ ~r{deploy/migrate failed with exit 1\. Conductor does not start\.\z}
    assert output =~ "no such table: burn_downs"
  end

  # conductor#190: the real `migrate:` is a program path in the run copy; `System.cmd/3` alone finds it only in PATH.
  test "a migration whose program is a path in the run copy runs", %{tmp_dir: tmp} do
    deploy = Application.fetch_env!(:conductor, Conductor.Runtime.Deploy)
    File.mkdir_p!(Path.join(tmp, "bin"))
    File.cp!(hd(deploy[:migrate]), Path.join(tmp, "bin/migrate"))
    on_exit(fn -> Application.put_env(:conductor, Conductor.Runtime.Deploy, deploy) end)

    Application.put_env(
      :conductor,
      Conductor.Runtime.Deploy,
      Keyword.put(deploy, :migrate, ["bin/migrate"])
    )

    assert :ok = run(&Release.migrate/2, tmp)
  end
end
