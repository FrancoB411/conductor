defmodule Mix.Tasks.Test.Partitions do
  @shortdoc "Runs the test suite in partitions at the same time, one BEAM and one SQLite file each"
  @moduledoc """
  Runs the test suite in partitions at the same time (conductor#407, Conductor.TestPartitions). `mix precommit` and
  the job suite of CI run it.

      mix test.partitions [--partitions N] [--cover] [args of mix test]

    * `--partitions` - the number of partitions; `Conductor.TestPartitions.count/0` by default, the one count of
      `mix precommit` and CI.
    * `--cover` - each partition exports its coverage, and the task merges it into `cover/cobertura.xml`. CI passes
      it; `mix precommit` can pass it too, with no other change.

  At the same time, the whole-suite check runs the one test that needs every test file in one BEAM
  (`Conductor.TestPartitions.whole_suite_args/0`). The task fails and names each partition that failed, and the
  whole-suite check if it failed. It compiles once first, so the runs start on a compiled app, and it installs the
  Tailwind and esbuild binaries once, so no two partitions download one at the same time.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor

  alias Conductor.TestPartitions

  @impl Mix.Task
  def run(args) do
    {opts, rest} = OptionParser.parse!(args, strict: [partitions: :integer, cover: :boolean])
    count = Keyword.get(opts, :partitions, TestPartitions.count())
    Mix.Task.run("compile")

    # The partitions that build the site (Conductor.BuiltSite) each download a missing Tailwind or esbuild binary. One
    # partition then ran the binary while another wrote it, and failed with :eacces. So the task installs them once.
    Mix.Task.run("tailwind.install", ["--if-missing"])
    Mix.Task.run("esbuild.install", ["--if-missing"])

    run = &TestPartitions.run(count, &1, max_cases(rest, count), whole_suite_check: true)

    failed =
      if opts[:cover] do
        File.rm_rf!("cover")
        failed = run.("coveralls.cobertura")
        TestPartitions.merge_coverage("cover")
        failed
      else
        run.("test")
      end

    if failed != [], do: Mix.raise("Failed of #{count} partitions: #{Enum.join(failed, ", ")}.")
  end

  # ExUnit runs twice as many async cases as the machine has cores; the partitions share the cores, so each one runs
  # its part of them. A test that waits a fixed time then fails less often on a full machine.
  defp max_cases(args, count) do
    if "--max-cases" in args,
      do: args,
      else: ["--max-cases", to_string(max(2, div(2 * System.schedulers_online(), count))) | args]
  end
end
