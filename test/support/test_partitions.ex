defmodule Conductor.TestPartitions do
  @moduledoc """
  Runs the test suite in partitions at the same time, one BEAM each (conductor#407, `mix test.partitions`).

  Each partition is a `mix test --partitions N` with its own `MIX_TEST_PARTITION`, so it writes its own SQLite file
  (config/test.exs) and starts its own named processes. With `--cover`, each partition runs `mix coveralls.cobertura`,
  which exports `cover/<partition>.coverdata`; then `merge_coverage/1` writes one `cover/cobertura.xml` from all of
  them, the report that the changed-line check of CI reads (conductor#368, conductor#385).

  Docs: docs/decisions/20261209225301-tests-run-in-partitions.md.
  """

  alias ExCoveralls.ConfServer
  alias ExCoveralls.Cover

  # The one partition count of `mix precommit` and CI: the workstation runs CI and up to 6 Engineers at once, and the
  # tests that wait a fixed short time failed at 14 partitions on a full machine.
  @count 4

  @doc "The number of partitions that `mix test.partitions` runs when no `--partitions` names one."
  def count, do: @count

  @doc """
  Runs `count` partitions of `task` with `args` at the same time, and prints the output of each one when it ends.
  Returns the names of the runs that failed, in order: the number of a partition, or `"the whole-suite check"`.
  `opts[:command]` is the program of each run, `mix` by default. `opts[:whole_suite_check]` adds one more run at the
  same time, `mix test` of the one test that needs every test file in one BEAM (`whole_suite_args/0`).
  """
  def run(count, task, args, opts \\ []) do
    command = Keyword.get(opts, :command, "mix")
    started = System.monotonic_time(:millisecond)

    partitions =
      for number <- 1..count do
        %{
          name: number,
          title: "Partition #{number} of #{count}",
          args: [task, "--partitions", to_string(count) | args],
          env: [{"MIX_TEST_PARTITION", to_string(number)}]
        }
      end

    check = %{
      name: "the whole-suite check",
      title: "The whole-suite check",
      args: whole_suite_args(),
      env: [{"MIX_TEST_PARTITION", nil}]
    }

    runs = if opts[:whole_suite_check], do: partitions ++ [check], else: partitions

    failed =
      runs
      |> Task.async_stream(&run_one(&1, command),
        max_concurrency: length(runs),
        ordered: false,
        timeout: :infinity
      )
      |> Enum.flat_map(fn {:ok, result} -> report(result) end)
      |> Enum.sort()

    Mix.shell().info("#{count} partitions ran at the same time in #{seconds_since(started)} s.")
    failed
  end

  @doc """
  The arguments of the whole-suite check. Each partition loads only its own test files, so the test that every feature
  file runs (app-template#11, test/features/every_feature_runs_test.exs) gives no verdict there. This run loads every
  test file in one BEAM and runs that test alone, with no partition, so it writes conductor_test.db.
  """
  def whole_suite_args, do: ["test", "--only", "module:Elixir.Conductor.EveryFeatureRunsTest"]

  defp run_one(run, command) do
    started = System.monotonic_time(:millisecond)
    {output, status} = System.cmd(command, run.args, env: run.env, stderr_to_stdout: true)
    Map.merge(run, %{status: status, output: output, seconds: seconds_since(started)})
  end

  defp report(%{name: name, title: title, status: status, output: output, seconds: seconds}) do
    Mix.shell().info("""
    ==== #{title}: exit #{status}, #{seconds} s ====
    #{without_coverage_table(output)}\
    """)

    if status == 0, do: [], else: [name]
  end

  defp seconds_since(started) do
    Float.round((System.monotonic_time(:millisecond) - started) / 1000, 1)
  end

  # Each partition prints ExCoveralls' table of its own part of the coverage; only the merged table counts.
  defp without_coverage_table(output) do
    output |> String.split(~r/^-{16}\nCOV /m, parts: 2) |> hd()
  end

  @doc """
  Writes `cobertura.xml` in `output_dir` from the coverage that the partitions exported to `dir`, with the settings of
  coveralls.json, and prints ExCoveralls' summary.
  """
  def merge_coverage(dir, output_dir \\ "cover") do
    compile_path = Mix.Project.compile_path()
    ConfServer.start()
    Cover.compile(compile_path)
    Cover.import(dir)
    ExCoveralls.execute([type: "cobertura", output_dir: output_dir], compile_path, [])
  end
end
