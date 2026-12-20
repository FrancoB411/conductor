defmodule Conductor.Features.Conductor438Test do
  # dendral/conductor#438: the jobs e2e-1 and e2e-2 of PR QA run the end-to-end tests in two parts at the same time
  # (Conductor.E2eParts, `mix test.e2e`), and the job e2e reports one check for both. The scenarios read the jobs of
  # .gitea/workflows/pr-qa.yml, run the real step of each part with a stand-in `mix`, and run the real steps of the
  # jobs e2e and test with stand-in results.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-438.feature"

  alias Conductor.Adapters.GitHost.Gitea.Workflows
  alias Conductor.E2eParts
  alias Conductor.PrQa
  alias Mix.Tasks.Test.E2e

  @moduletag :tmp_dir

  @workflow ".gitea/workflows/pr-qa.yml"
  @step "End-to-end checks in a real browser"

  # The job of each part: e2e-1 runs part 1, e2e-2 runs part 2.
  @parts %{"e2e-1" => 1, "e2e-2" => 2}

  # Scenario: Each e2e test runs in exactly one part

  defgiven ~r/^the e2e tests of master\z/, _, _state do
    {:ok, %{files: E2eParts.all_test_files()}}
  end

  defwhen ~r/^CI runs PR QA on a pull request that changes code\z/, _, _state do
    {:ok, %{jobs: jobs()}}
  end

  defthen ~r/^two e2e jobs run at the same time\z/, _, %{jobs: jobs} do
    assert E2eParts.numbers() == [1, 2]
    assert Enum.sort(Map.values(@parts)) == E2eParts.numbers()

    for {name, number} <- @parts do
      job = jobs[name]
      assert job, "#{@workflow}: no job #{name}"

      # Each part waits only on the image job, which builds its image once for the run (conductor#589).
      assert job["needs"] == "image", "#{@workflow}: the job #{name} waits on another job"

      assert job["env"]["PART"] == to_string(number),
             "#{@workflow}: the job #{name} does not run part #{number}"

      assert step(job)["run"] =~ ~r/^mix test\.e2e "\SPART"\s*\z/m
    end
  end

  defthen ~r/^each e2e test runs in exactly one of them\z/, _, %{files: files} do
    assert "test/conductor_web/storybook_visual_test.exs" in files
    assert "test/features/conductor_364_test.exs" in files

    # The step reads the files of each part once, because each read walks `test/**`. A read per file of the suite took
    # more than 60 s on a loaded CI runner (conductor#537).
    part_files = Map.new(E2eParts.numbers(), &{&1, MapSet.new(E2eParts.files(&1))})

    for file <- files do
      parts = for {number, part} <- Enum.sort(part_files), file in part, do: number

      assert length(parts) == 1,
             "#{file} is in the parts #{inspect(parts)}, not in exactly one part"
    end

    for file <- E2eParts.first() do
      assert file in files, "#{file} of part 1 is no test file of the suite"
      assert e2e_file?(file), "#{file} of part 1 holds no e2e test"
    end

    for number <- E2eParts.numbers() do
      assert E2eParts.args(number) == [
               "--only",
               "e2e",
               "--slowest-modules",
               "40" | E2eParts.files(number)
             ]
    end
  end

  # Scenario: A failed e2e test fails the gate

  defgiven ~r/^an e2e test that fails\z/, _, %{tmp_dir: tmp} do
    {:ok, %{mix: stand_in_mix(tmp)}}
  end

  # Each part runs its real step with the PART of its job; the stand-in `mix` fails for part 2.
  defwhen ~r/^CI runs PR QA\z/, _, %{mix: mix, tmp_dir: tmp} do
    jobs = jobs()

    results =
      for name <- Map.keys(@parts), into: %{} do
        job = jobs[name]
        env = [{"PATH", "#{mix}:#{System.get_env("PATH")}"}, {"PART", job["env"]["PART"]}]
        {name, PrQa.sh(step(job)["run"], cd: tmp, env: env)}
      end

    {:ok, %{results: results}}
  end

  defthen ~r/^the e2e job that runs it fails\z/, _, %{results: results, tmp_dir: tmp} do
    assert {_out, 0} = results["e2e-1"]
    assert {out, code} = results["e2e-2"]
    assert code != 0, out
    assert File.read!(Path.join(tmp, "mix-args")) =~ "test.e2e 2"
  end

  # The job e2e and the gate job test each name the part that failed, e2e-2, and not the part that passed.
  defthen ~r/^the job test fails and names that e2e job\z/, _, _state do
    jobs = jobs()
    [e2e] = jobs["e2e"]["steps"]
    {out, code} = PrQa.gate(e2e["run"], %{"e2e-2" => "failure"})
    assert code != 0
    assert out =~ "e2e-2 (failure)", out
    refute out =~ "e2e-1 (", out

    gate = jobs["test"]
    assert "e2e-1" in gate["needs"] and "e2e-2" in gate["needs"]
    [step] = gate["steps"]
    {out, code} = PrQa.gate(step["run"], %{"e2e-2" => "failure", "e2e" => "failure"})
    assert code != 0
    assert out =~ "e2e-2 (failure)", out
    refute out =~ "e2e-1 (", out
  end

  # Two jobs, not a matrix, so the jobs e2e and test can name the part that failed. They stay one design: a change of
  # one job that the other lacks fails here.
  test "the jobs e2e-1 and e2e-2 run the same steps, and differ only in PART" do
    jobs = jobs()

    [one, two] =
      for name <- ["e2e-1", "e2e-2"], do: update_in(jobs[name], ["env"], &Map.delete(&1, "PART"))

    assert one == two, "#{@workflow}: the jobs e2e-1 and e2e-2 differ in more than PART"
  end

  # Conductor reads the required checks from the workflows of master, and master requires `PR QA / e2e (pull_request)`.
  test "the job e2e reports the check PR QA / e2e: it passes only when both parts pass, and names each other part" do
    e2e = jobs()["e2e"]
    assert Enum.sort(e2e["needs"]) == Enum.sort(Map.keys(@parts))
    assert e2e["if"] == "always()", "the job e2e reports also when a part fails"
    refute e2e["container"]
    [step] = e2e["steps"]

    assert {_out, 0} = PrQa.gate(step["run"], %{})

    for part <- Map.keys(@parts), result <- ["failure", "cancelled", "skipped"] do
      {out, code} = PrQa.gate(step["run"], %{part => result})
      assert code != 0, "the job e2e passes when #{part} ends #{result}"
      assert out =~ "#{part} (#{result})", out
    end
  end

  test "each part runs in its own container and network: no folder, port or database file is shared" do
    for name <- Map.keys(@parts) do
      job = jobs()[name]

      assert job["container"]["image"],
             "#{@workflow}: the job #{name} runs in no container of its own"

      refute job["container"]["volumes"], "#{@workflow}: the job #{name} shares a host folder"

      refute (job["container"]["options"] || "") =~ "network",
             "#{@workflow}: the job #{name} shares a network"

      refute job["services"]
    end
  end

  test "each part keeps the pictures of a failed visual test in an artifact of its own" do
    for name <- Map.keys(@parts) do
      upload =
        Enum.find(
          jobs()[name]["steps"],
          &(&1["uses"] == "actions/upload-artifact@v3" and &1["if"] =~ "failure()")
        )

      assert upload, "#{@workflow}: the job #{name} keeps no picture of a failed visual test"
      assert upload["with"]["name"] =~ ~r/^visual-pictures-.\{\{ env\.PART \}\}\z/
    end
  end

  test "the required checks PR QA / test and PR QA / e2e stay, and each job reports its own check" do
    jobs = jobs()
    required = Workflows.required(@workflow, File.read!(@workflow), :unknown)

    for check <- ["test", "e2e", "e2e-1", "e2e-2"],
        do: assert("PR QA / #{check} (pull_request)" in required)

    assert Enum.sort(required) ==
             for({key, _job} <- Enum.sort(jobs), do: "PR QA / #{key} (pull_request)")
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
    assert step, "#{@workflow}: a job of the browser tests has no step #{inspect(@step)}"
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
