defmodule Conductor.SameInputs do
  @moduledoc """
  A pull request in a clone, and the four jobs of PR QA that skip inputs that passed (conductor#776), for the tests that
  run these jobs on it with `Conductor.CiJob`.
  """

  import Conductor.TestGit

  alias Conductor.CiJob
  alias Conductor.PrQa

  # Each skippable job, with the step that runs its tests.
  @tests %{
    "law-mutants" => "The broken copies",
    "laws" => "The laws",
    "e2e-1" => "End-to-end checks in a real browser",
    "e2e-2" => "End-to-end checks in a real browser"
  }

  @doc "The names of the skippable jobs."
  def jobs, do: Map.keys(@tests)

  @doc "The step of the job `job` that runs its tests."
  def tests(job), do: Map.fetch!(@tests, job)

  @doc "A pull request in `tmp` that changes the core, with an empty CI cache."
  def pull_request!(tmp) do
    ci = PrQa.pull_request_clone!(tmp, ["lib/conductor/core/stops.ex", "guides/start.md"])
    File.mkdir_p!(Path.join(ci, "scripts"))
    File.cp!("scripts/job_inputs.exs", Path.join(ci, "scripts/job_inputs.exs"))
    commit!(ci, "the script")
    File.mkdir_p!(Path.join(tmp, "cache"))
    %{ci: ci, tmp: tmp, cache: Path.join(tmp, "cache")}
  end

  @doc "Pushes a commit that changes the file `path`."
  def push!(%{ci: ci}, path) do
    File.mkdir_p!(Path.dirname(Path.join(ci, path)))
    File.write!(Path.join(ci, path), "# one more line\n", [:append])
    commit!(ci, "change #{path}")
  end

  @doc "Runs the job `job` on the pull request, as `Conductor.CiJob.run/3`."
  def run(%{ci: ci, tmp: tmp, cache: cache}, job, run, opts \\ []),
    do: CiJob.run(job, ci, [tmp: tmp, cache: cache, run: run] ++ opts)

  @doc "The records in the CI cache."
  def records(%{cache: cache}), do: File.ls!(cache)
end
