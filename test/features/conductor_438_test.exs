defmodule Conductor.Features.Conductor438Test do
  # dendral/conductor#438: the job e2e-part of PR QA runs the end-to-end tests in two parts at the same time, one part
  # in each run of its matrix (Conductor.E2eParts, `mix test.e2e`), and the job e2e reports one check for both. The
  # scenarios read the jobs of .gitea/workflows/pr-qa.yml, run the real step of a part with a stand-in `mix`, and run
  # the real steps of the jobs e2e and test with stand-in results.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-438.feature"

  alias Conductor.Adapters.GitHost.Gitea.Workflows
  alias Conductor.E2eParts
  alias Conductor.PrQa
  alias Mix.Tasks.Test.E2e

  @moduletag :tmp_dir

  @workflow ".gitea/workflows/pr-qa.yml"
  @step "End-to-end checks in a real browser"

  # Scenario: Each e2e test runs in exactly one part

  defgiven ~r/^the e2e tests of master\z/, _, _state do
    {:ok, %{files: E2eParts.all_test_files()}}
  end

  defwhen ~r/^CI runs PR QA on a pull request that changes code\z/, _, _state do
    {:ok, %{jobs: jobs()}}
  end

  defthen ~r/^two e2e jobs run at the same time\z/, _, %{jobs: jobs} do
    e2e = jobs["e2e-part"]
    assert e2e["strategy"]["matrix"] == %{"part" => E2eParts.numbers()}
    assert E2eParts.numbers() == [1, 2]
    refute e2e["needs"], "#{@workflow}: the job e2e-part waits on another job"
    assert e2e["strategy"]["fail-fast"] == false, "a failed part does not cancel the other part"
    assert step(e2e)["run"] =~ ~r/^mix test\.e2e .\{\{ matrix\.part \}\}\s*\z/m
  end

  defthen ~r/^each e2e test runs in exactly one of them\z/, _, %{files: files} do
    assert "test/conductor_web/storybook_visual_test.exs" in files
    assert "test/features/conductor_364_test.exs" in files

    for file <- files do
      parts = for number <- E2eParts.numbers(), file in E2eParts.files(number), do: number

      assert length(parts) == 1,
             "#{file} is in the parts #{inspect(parts)}, not in exactly one part"
    end

    for file <- E2eParts.first() do
      assert file in files, "#{file} of part 1 is no test file of the suite"
      assert e2e_file?(file), "#{file} of part 1 holds no e2e test"
    end

    for number <- E2eParts.numbers() do
      assert E2eParts.args(number) == ["--only", "e2e" | E2eParts.files(number)]
    end
  end

  # Scenario: A failed e2e test fails the gate

  defgiven ~r/^an e2e test that fails\z/, _, %{tmp_dir: tmp} do
    {:ok, %{mix: stand_in_mix(tmp)}}
  end

  defwhen ~r/^CI runs PR QA\z/, _, %{mix: mix, tmp_dir: tmp} do
    run = step(jobs()["e2e-part"])["run"]

    results =
      for number <- E2eParts.numbers(), into: %{} do
        script = String.replace(run, ~r/.\{\{ matrix\.part \}\}/, to_string(number))
        {number, PrQa.sh(script, cd: tmp, env: [{"PATH", "#{mix}:#{System.get_env("PATH")}"}])}
      end

    {:ok, %{results: results}}
  end

  defthen ~r/^the e2e job that runs it fails\z/, _, %{results: results, tmp_dir: tmp} do
    assert {_out, 0} = results[1]
    assert {out, code} = results[2]
    assert code != 0, out
    assert File.read!(Path.join(tmp, "mix-args")) =~ "test.e2e 2"
  end

  # The job e2e reads one result for both runs of the matrix e2e-part, and the gate job test reads the job e2e.
  defthen ~r/^the job test fails and names that e2e job\z/, _, _state do
    jobs = jobs()
    [e2e] = jobs["e2e"]["steps"]
    {out, code} = PrQa.gate(e2e["run"], %{"e2e-part" => "failure"})
    assert code != 0
    assert out =~ "e2e-part (failure)", out

    gate = jobs["test"]
    assert "e2e" in gate["needs"]
    [step] = gate["steps"]
    {out, code} = PrQa.gate(step["run"], %{"e2e" => "failure"})
    assert code != 0
    assert out =~ "e2e (failure)"
  end

  # Conductor reads the required checks from the workflows of master, and master requires `PR QA / e2e (pull_request)`.
  # A run of the matrix gives the status e2e-part (1), so the job e2e gives that status for both runs.
  test "the job e2e reports the check PR QA / e2e: it passes only when both parts pass" do
    e2e = jobs()["e2e"]
    assert e2e["needs"] == ["e2e-part"]
    assert e2e["if"] == "always()", "the job e2e reports also when a part fails"
    refute e2e["container"]
    refute e2e["strategy"]
    [step] = e2e["steps"]

    assert {_out, 0} = PrQa.gate(step["run"], %{})

    for result <- ["failure", "cancelled", "skipped"] do
      {out, code} = PrQa.gate(step["run"], %{"e2e-part" => result})
      assert code != 0, "the job e2e passes when e2e-part ends #{result}"
      assert out =~ "e2e-part (#{result})", out
    end
  end

  test "each part runs in its own container and network: no folder, port or database file is shared" do
    e2e = jobs()["e2e-part"]

    assert e2e["container"]["image"],
           "#{@workflow}: the job e2e-part runs in no container of its own"

    refute e2e["container"]["volumes"],
           "#{@workflow}: the parts of the job e2e-part share a host folder"

    refute (e2e["container"]["options"] || "") =~ "network",
           "#{@workflow}: the parts share a network"

    refute e2e["services"]
  end

  test "each part keeps the pictures of a failed visual test in an artifact of its own" do
    steps = jobs()["e2e-part"]["steps"]

    upload =
      Enum.find(steps, &(&1["uses"] == "actions/upload-artifact@v3" and &1["if"] =~ "failure()"))

    assert upload, "#{@workflow}: the job e2e-part keeps no picture of a failed visual test"
    assert upload["with"]["name"] =~ ~r/^visual-pictures-.\{\{ matrix\.part \}\}\z/
  end

  test "the required checks stay PR QA / test and PR QA / e2e, and each required job reports" do
    jobs = jobs()
    required = Workflows.required(@workflow, File.read!(@workflow))
    assert "PR QA / test (pull_request)" in required
    assert "PR QA / e2e (pull_request)" in required

    # The reader leaves out a job with a matrix, as Gitea names each of its runs: the job e2e reports for it.
    assert Enum.sort(required) ==
             for(
               {key, job} <- Enum.sort(jobs),
               not Map.has_key?(job, "strategy"),
               do: "PR QA / #{key} (pull_request)"
             )

    refute "PR QA / e2e-part (pull_request)" in required
  end

  test "mix test.e2e refuses a part that does not exist" do
    assert_raise Mix.Error, ~r/No part 3/, fn -> E2e.run(["3"]) end
    assert_raise Mix.Error, ~r/Usage/, fn -> E2e.run([]) end
  end

  # A test file holds an e2e test when it tags its module e2e, or when it runs a feature file with an e2e scenario.
  defp e2e_file?(file) do
    text = File.read!(file)

    text =~ "@moduletag :e2e" or
      case Regex.run(~r/file: "([\w.-]+\.feature)"/, text) do
        [_match, feature] -> File.read!(Path.join("test/features", feature)) =~ ~r/^\s*@e2e\b/m
        nil -> false
      end
  end

  defp jobs, do: @workflow |> YamlElixir.read_from_file!() |> Map.fetch!("jobs")

  defp step(job) do
    step = Enum.find(job["steps"], &(&1["name"] == @step))
    assert step, "#{@workflow}: the job e2e-part has no step #{inspect(@step)}"
    step
  end

  # A stand-in for `mix` and `npm`: `mix` writes its arguments to mix-args and fails for part 2, as `mix test.e2e 2`
  # fails when one of its tests fails. Returns the folder of the stand-ins, for the front of PATH.
  defp stand_in_mix(tmp) do
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    File.mkdir_p!(Path.join(tmp, "test/visual"))

    File.write!(Path.join(bin, "mix"), """
    #!/bin/sh
    echo "$@" >> "#{tmp}/mix-args"
    [ "$2" = 2 ] && exit 2
    exit 0
    """)

    File.write!(Path.join(bin, "npm"), "#!/bin/sh\nexit 0\n")
    for name <- ["mix", "npm"], do: File.chmod!(Path.join(bin, name), 0o755)
    bin
  end
end
