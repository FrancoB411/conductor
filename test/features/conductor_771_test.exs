defmodule Conductor.Features.Conductor771Test do
  # dendral/conductor#771: CI splits the browser tests into the jobs e2e-1 and e2e-2 by the measured time of each test
  # file (Conductor.E2eParts). test/features/conductor_613_test.exs keeps the rule "Each browser test file has a
  # measured time" for the real files; the second scenario gives the same check a new file. The CI Sensor of
  # conductor#670 reads the real times of the jobs, so the third scenario proves the two budgets that it compares with.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-771.feature"

  alias Conductor.Core.CiCatalog
  alias Conductor.E2eParts

  @moduletag :tmp_dir

  @now 1_798_300_000

  # Scenario: CI splits the files

  defgiven ~r/^the measured time of each browser test file\z/, _, _state do
    {:ok, %{files: E2eParts.files(), seconds: E2eParts.seconds()}}
  end

  defwhen ~r/^CI splits the files into two parts\z/, _, %{files: files} do
    parts = Enum.map(E2eParts.numbers(), &E2eParts.files/1)
    assert Enum.sort(Enum.concat(parts)) == files
    {:ok, %{parts: parts}}
  end

  defthen ~r/^the two parts differ by less than 1 minute\z/, _, %{
    parts: [one, two],
    seconds: seconds
  } do
    assert abs(E2eParts.time(one, seconds) - E2eParts.time(two, seconds)) < 60
  end

  # Scenario: A Card adds a browser test file

  defgiven ~r/^a new browser test file with no measured time\z/, _, %{tmp_dir: tmp} do
    file = Path.join(tmp, "new_test.exs")
    File.write!(file, "defmodule NewTest do\n  use ExUnit.Case\n  @moduletag :e2e\nend\n")
    assert E2eParts.e2e?(file)
    {:ok, %{new_file: file}}
  end

  defwhen ~r/^the test suite runs\z/, _, %{new_file: file} do
    {:ok, %{result: E2eParts.check([file | E2eParts.files()], E2eParts.seconds())}}
  end

  defthen ~r/^one test fails and names the file and the command that measures it\z/, _, %{
    new_file: file,
    result: result
  } do
    assert {:error, message} = result
    assert message =~ "#{file} has no measured time"
    assert message =~ "mix test --only e2e --slowest-modules 1 #{file}"
  end

  # Scenario: The jobs keep their budget

  defgiven ~r/^the merged change\z/, _, _state do
    :ok
  end

  defwhen ~r/^Conductor reads the CI jobs of a day\z/, _, _state do
    runs =
      for n <- 1..20, at = @now - n * 3600 do
        jobs = for name <- ["e2e-1", "e2e-2"], do: job(name, at)

        %{
          repo: "conductor",
          id: n,
          workflow: "PR QA",
          created_at: at,
          over?: true,
          jobs: jobs
        }
      end

    {:ok, %{catalog: CiCatalog.catalog(runs, @now)}}
  end

  # The fixed budget of the config, not one that Conductor learns from slow runs.
  defthen ~r/^the 90th percentile of "PR QA \/ e2e-1" and of "PR QA \/ e2e-2" is under 8 minutes\z/,
          _,
          %{catalog: catalog} do
    for name <- ["conductor PR QA / e2e-1", "conductor PR QA / e2e-2"] do
      assert %{kind: :ci_job, budget: 8, run_time: time} = catalog[name]
      assert time < 8
    end
  end

  defp job(name, at),
    do: %{
      name: name,
      needs: [],
      status: :done,
      conclusion: "success",
      started_at: at,
      ended_at: at + 7 * 60,
      again?: false
    }
end
