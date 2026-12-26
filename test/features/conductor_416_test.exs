defmodule Conductor.Features.Conductor416Test do
  # dendral/conductor#416: CI runs its static checks, its browser tests and its test suite as separate jobs at the same
  # time. The scenario reads the job graph of .gitea/workflows/pr-qa.yml. The gate job named test went with
  # conductor#775: Conductor requires each job by its own name (test/features/conductor_775_test.exs).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-416.feature"

  @workflow ".gitea/workflows/pr-qa.yml"

  # Each part job, with the commands that only it runs.
  @parts %{
    "checks" => [
      "scripts/check-shortcut-tags.sh",
      "elixir scripts/check-retired-words.exs",
      "Conductor.PendingStubs.main()",
      "mix format --check-formatted",
      "mix compile --warnings-as-errors",
      "env MIX_ENV=dev mix compile --warnings-as-errors",
      "mix xref graph --format cycles",
      "mix credo --strict"
    ],
    # The jobs e2e-1 and e2e-2 each run one part of `mix test --only e2e` (conductor#438).
    "e2e-1" => ["mix test.e2e"],
    "suite" => [
      "mix test.partitions --cover",
      "mix test --only gitleaks",
      "elixir scripts/changed-lines-covered.exs"
    ],
    "laws" => ["mix test --only laws"]
  }

  # The part jobs that run Elixir on the deps and _build of the image's Elixir. The job laws keeps its own cache, as
  # it builds Lean in deps.
  @mix_parts ["checks", "e2e-1", "e2e-2", "suite"]

  # e2e-2 runs the steps of e2e-1 with another PART (test/features/conductor_438_test.exs), so it runs its commands too.
  @twins %{"e2e-2" => "e2e-1"}

  # Scenario: The parts run in parallel

  defgiven ~r/^a pull request that changes code\z/, _, _state do
    {:ok, %{jobs: jobs()}}
  end

  defwhen ~r/^CI runs\z/, _, _state do
    :ok
  end

  defthen ~r/^the static checks, the browser tests and the test suite each run in their own job, at the same time\z/,
          _,
          %{jobs: jobs} do
    for {part, commands} <- @parts do
      assert Map.has_key?(jobs, part), "#{@workflow}: no job #{part}"
      assert_waits_only_on_image(jobs, part)

      for command <- commands do
        assert runs(jobs[part]) =~ command,
               "#{@workflow}: the job #{part} does not run #{command}"

        for {other, job} <- jobs, other != part, @twins[other] != part do
          refute runs(job) =~ command,
                 "#{@workflow}: the job #{other} runs #{command}, a command of #{part}"
        end
      end
    end
  end

  test "a text-only pull request skips the code steps of each part, through its step Code changed?" do
    jobs = jobs()

    for part <- @mix_parts ++ ["laws"] do
      steps = jobs[part]["steps"]
      index = Enum.find_index(steps, &(&1["name"] == "Code changed?"))
      assert index, "#{@workflow}: the job #{part} has no step Code changed?"

      for step <- Enum.drop(steps, index + 1) do
        assert step["if"] =~ "steps.changes.outputs.code == 'true'",
               "#{@workflow}: the job #{part} runs #{inspect(step["name"] || step["run"] || step["uses"])} " <>
                 "on a text-only pull request"
      end
    end
  end

  test "each part that runs mix restores the deps and _build cache, so no part compiles from cold" do
    jobs = jobs()

    for part <- @mix_parts do
      assert Enum.any?(jobs[part]["steps"], fn step ->
               step["uses"] == "actions/cache@v3" and step["with"]["path"] =~ "deps" and
                 step["with"]["path"] =~ "_build" and
                 step["with"]["key"] =~ "hashFiles('mix.lock')"
             end),
             "#{@workflow}: the job #{part} does not restore the deps and _build cache"
    end
  end

  # The old job test compiled in dev and in test before its browser step, and the jobs e2e-1 and e2e-2 do the same:
  # - assets/css/app.css scans the colocated parts of the dev build for classes, and the cache can hold a stale copy.
  # - A Storybook snippet prints the attributes of a variation in the order of its map, and a map of atoms keeps the
  #   order in which the VM made the atoms. When `mix test` compiles the app itself, the compiler makes the atoms in
  #   another order, and the snippets of top_bar and big_card of CI runs 19979 and 19991 differed from their baselines.
  test "the jobs e2e-1 and e2e-2 compile in dev and in test before their browser step, as the old job test did" do
    assert File.read!("assets/css/app.css") =~ "_build/dev/phoenix-colocated"

    for job <- ["e2e-1", "e2e-2"], run <- ["env MIX_ENV=dev mix compile", "mix compile"] do
      steps = jobs()[job]["steps"]
      browser = Enum.find_index(steps, &(&1["name"] == "End-to-end checks in a real browser"))
      assert browser, "#{@workflow}: the job #{job} has no browser step"
      compile = Enum.find_index(steps, &(&1["run"] == run))
      assert compile, "#{@workflow}: the job #{job} does not run #{run}"
      assert compile < browser, "#{@workflow}: the job #{job} runs #{run} after its browser step"
    end
  end

  defp jobs, do: @workflow |> YamlElixir.read_from_file!() |> Map.fetch!("jobs")

  defp runs(job), do: Enum.map_join(job["steps"], "\n", &(&1["run"] || ""))

  # A part waits only on the image job, which builds its image once for the run (conductor#589).
  defp assert_waits_only_on_image(jobs, part) do
    assert List.wrap(jobs[part]["needs"]) == ["image"],
           "#{@workflow}: the job #{part} waits on another job"
  end
end
