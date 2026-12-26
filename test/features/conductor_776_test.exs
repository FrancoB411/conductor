defmodule Conductor.Features.Conductor776Test do
  # dendral/conductor#776: a CI job ends at once when its exact inputs already passed. The scenarios run the real steps
  # of the four skippable jobs of .gitea/workflows/pr-qa.yml on a pull request in a clone, with a folder as the CI cache
  # (Conductor.CiJob). The steps that cost minutes only count as run. The minute of the first scenario is a smoke check
  # of the pull request: here no step that costs time runs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-776.feature"

  import Conductor.SameInputs

  @moduletag :tmp_dir

  # The steps that a skipped job may run: each ends in seconds.
  @cheap [
    "The image job gave this job its image",
    "actions/checkout@v4",
    "Code changed?",
    "Broken-copy inputs changed?",
    "A core change has its law",
    "The inputs of this job",
    "actions/cache/restore@v3",
    "The same inputs passed before"
  ]

  # Scenario: A push changes only text

  defgiven ~r/^a pull request whose jobs all passed\z/, _, %{tmp_dir: tmp} do
    {:ok, %{pull: green_pull_request!(tmp), jobs: jobs()}}
  end

  defwhen ~r/^the Engineer pushes a commit that changes only a guide\z/, _, state do
    push!(state.pull, "guides/start.md")
    {:ok, %{results: Map.new(state.jobs, &{&1, run(state.pull, &1, 2)})}}
  end

  defthen ~r/^each job with the same inputs passes within 1 minute\z/, _, %{results: results} do
    assert map_size(results) == 4

    for {job, result} <- results do
      assert result.passed?, "#{job}:\n#{result.log}"
      assert result.ran -- @cheap == [], "the job #{job} runs a step that costs time"
    end
  end

  defthen ~r/^its log names the run that passed before\z/, _, %{results: results} do
    for {job, result} <- results, do: assert(result.log =~ "run 1, commit ", job)
  end

  # Scenario: One input changes

  defgiven ~r/^a green run of the job "law-mutants"\z/, _, %{tmp_dir: tmp} do
    pull = pull_request!(tmp)
    assert run(pull, "law-mutants", 1).passed?
    {:ok, %{pull: pull}}
  end

  defwhen ~r/^the Engineer pushes a change of one of its inputs\z/, _, %{pull: pull} do
    push!(pull, "lib/conductor/core/stops.ex")
    {:ok, %{results: %{"law-mutants" => run(pull, "law-mutants", 2)}}}
  end

  defthen(~r/^the job runs all its tests\z/, _, %{results: results}, do: assert_all_ran(results))

  # Scenario: The earlier run was red

  defgiven ~r/^a red run of a job\z/, _, %{tmp_dir: tmp} do
    pull = pull_request!(tmp)
    refute run(pull, "laws", 1, red: tests("laws")).passed?
    {:ok, %{pull: pull, jobs: ["laws"]}}
  end

  # Scenario: The nightly run

  defgiven ~r/^a commit whose jobs all passed in the day\z/, _, %{tmp_dir: tmp} do
    {:ok, %{pull: green_pull_request!(tmp)}}
  end

  defwhen ~r/^the nightly run starts\z/, _, %{pull: pull} do
    {:ok, %{results: Map.new(jobs(), &{&1, run(pull, &1, 2, event: "schedule")})}}
  end

  defthen ~r/^each job runs all its tests\z/, _, %{results: results} do
    assert map_size(results) == 4
    assert_all_ran(results)
  end

  defp green_pull_request!(tmp) do
    pull = pull_request!(tmp)

    for job <- jobs() do
      result = run(pull, job, 1)
      assert result.passed?, "#{job}:\n#{result.log}"
      assert tests(job) in result.ran
    end

    pull
  end

  defp assert_all_ran(results) do
    for {job, result} <- results do
      assert result.passed?, "#{job}:\n#{result.log}"
      assert tests(job) in result.ran, "the job #{job} skips its tests:\n#{result.log}"
    end
  end
end
