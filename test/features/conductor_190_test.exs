defmodule Conductor.Features.Conductor190Test do
  # dendral/conductor#190: the start runs the migrate step of the release, `_build/prod/rel/conductor/bin/conductor`, a
  # program path relative to the run copy. The run copy here holds the stand-in migration of config/test.exs
  # (test/fixtures/shell/deploy/migrate) at the relative path bin/migrate.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the test changes the Deploy config.
  use Cabbage.Feature, async: false, file: "conductor-190.feature"

  import ExUnit.CaptureIO

  alias Conductor.Runtime.Deploy
  alias Conductor.Start.Release

  setup do
    run = Path.join(System.tmp_dir!(), "conductor-190-#{System.unique_integer([:positive])}")
    deploy = Application.fetch_env!(:conductor, Deploy)

    on_exit(fn ->
      Application.put_env(:conductor, Deploy, deploy)
      File.rm_rf!(run)
    end)

    {:ok, %{run: run, deploy: deploy}}
  end

  defgiven ~r/^a run copy whose migrate step is a program path relative to the run copy\z/,
           _,
           %{run: run, deploy: deploy} do
    File.mkdir_p!(Path.join(run, "bin"))
    File.cp!(hd(deploy[:migrate]), Path.join(run, "bin/migrate"))
    Application.put_env(:conductor, Deploy, Keyword.put(deploy, :migrate, ["bin/migrate"]))
    :ok
  end

  defwhen ~r/^the start migrates the run copy\z/, _, %{run: run} do
    test = self()

    out =
      capture_io(fn ->
        send(test, {:result, Release.migrate(run, [{"CONDUCTOR_COPY", "blue"}])})
      end)

    assert_received {:result, result}
    {:ok, %{result: result, out: out}}
  end

  defthen ~r/^the migration runs and the start goes on\z/, _, %{result: result, out: out} do
    assert result == :ok
    assert out =~ "the stand-in migration passed"
  end
end
