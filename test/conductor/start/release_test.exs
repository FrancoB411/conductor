defmodule Conductor.Start.ReleaseTest do
  # conductor#188: the start runs the build and the migration of the Deploy config. config/test.exs sets them to the
  # stand-ins of test/fixtures/shell/deploy/, so this test runs the real steps on a stand-in run copy.
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias Conductor.Start.Release

  @moduletag :tmp_dir

  defp run(fun, tmp) do
    test = self()
    capture_io(fn -> send(test, {:result, fun.(tmp, [{"CONDUCTOR_COPY", "blue"}])}) end)
    assert_received {:result, result}
    result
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
end
