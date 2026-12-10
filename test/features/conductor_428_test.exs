defmodule Conductor.Features.Conductor428Test do
  # dendral/conductor#428: each CI job that fetches deps skips `mix local.hex`, `mix local.rebar` and `mix deps.get`
  # when its cache step restores the exact key of mix.lock, so a network fault at repo.hex.pm cannot fail it. On a miss,
  # the job runs `mix deps.get` up to 3 times. The scenarios read the jobs of .gitea/workflows/pr-qa.yml, decide each
  # `if:` as the runner does, and run the real retry line with a stand-in mix and a stand-in sleep.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-428.feature"

  alias Conductor.PrQa

  @moduletag :tmp_dir

  @workflow ".gitea/workflows/pr-qa.yml"

  # The parts of the gate job test (conductor#416) that fetch deps, and the job laws.
  @test_parts ["checks", "e2e-1", "e2e-2", "suite"]
  @jobs @test_parts ++ ["laws"]

  # Each command that connects to hex.pm.
  @network ["mix deps.get", "mix local.hex", "mix local.rebar"]

  # Scenario: An unchanged mix.lock needs no network

  defgiven ~r/^the cache holds the deps of the mix.lock of the pull request\z/, _, _state do
    {:ok, %{jobs: jobs(), cache_hit: "true"}}
  end

  defgiven ~r/^repo.hex.pm refuses each connection\z/, _, _state do
    :ok
  end

  defwhen ~r/^CI runs the jobs test and laws\z/, _, %{jobs: jobs, cache_hit: hit} do
    {:ok, %{ran: Map.new(@jobs, &{&1, ran(jobs[&1], hit)})}}
  end

  defthen ~r/^the step "mix deps.get" is skipped in each job\z/, _, %{ran: ran, jobs: jobs} do
    for job <- @jobs do
      assert Enum.any?(jobs[job]["steps"], &(runs(&1) =~ "mix deps.get")),
             "#{@workflow}: the job #{job} has no deps"

      for step <- ran[job], command <- @network do
        refute runs(step) =~ command,
               "#{@workflow}: the job #{job} runs #{command} when its cache holds the deps of mix.lock"
      end
    end
  end

  # A job passes with no network when its cache brings Hex and rebar too: `mix` loads both from ~/.mix and ~/.hex.
  defthen ~r/^each job passes\z/, _, %{jobs: jobs} do
    for job <- @jobs do
      cache = deps_cache(jobs[job])

      for path <- ["deps", "_build", "~/.mix", "~/.hex"] do
        assert path in String.split(cache["with"]["path"], "\n", trim: true),
               "#{@workflow}: the deps cache of the job #{job} does not hold #{path}"
      end
    end
  end

  # Scenario: A changed mix.lock fetches with retries

  # A new mix.lock gives a new key, so the cache step finds no exact key and does not set cache-hit to 'true'.
  defgiven ~r/^the pull request changes mix.lock\z/, _, _state do
    jobs = jobs()

    for job <- @test_parts do
      assert deps_cache(jobs[job])["with"]["key"] =~ "hashFiles('mix.lock')",
             "#{@workflow}: the key of the deps cache of the job #{job} does not change with mix.lock"
    end

    {:ok, %{jobs: jobs, cache_hit: "false"}}
  end

  defgiven ~r/^repo.hex.pm refuses the first connection and accepts the second\z/, _, %{
    tmp_dir: tmp
  } do
    {:ok, %{bin: stand_ins(tmp, 1)}}
  end

  defwhen ~r/^CI runs the job test\z/, _, %{jobs: jobs, cache_hit: hit, bin: bin, tmp_dir: tmp} do
    results =
      for job <- @test_parts do
        [step] = Enum.filter(ran(jobs[job], hit), &(runs(&1) =~ "mix deps.get"))
        File.rm_rf!(Path.join(tmp, "log"))
        {job, fetch(step["run"], bin), File.read!(Path.join(tmp, "log"))}
      end

    {:ok, %{results: results}}
  end

  defthen ~r/^"mix deps.get" runs a second time after 15 seconds\z/, _, %{results: results} do
    for {job, _result, log} <- results do
      assert log == "mix deps.get\nsleep 15\nmix deps.get\n", "the job #{job}:\n#{log}"
    end
  end

  defthen ~r/^the job passes\z/, _, %{results: results} do
    for {job, {out, code}, _log} <- results, do: assert(code == 0, "the job #{job}:\n#{out}")
  end

  test "the step fails after the 3rd failure, with a pause of 15 and 30 seconds", %{tmp_dir: tmp} do
    bin = stand_ins(tmp, 3)
    [step] = Enum.filter(ran(jobs()["suite"], "false"), &(runs(&1) =~ "mix deps.get"))
    {out, code} = fetch(step["run"], bin)
    assert code != 0, out

    assert File.read!(Path.join(tmp, "log")) ==
             "mix deps.get\nsleep 15\nmix deps.get\nsleep 30\nmix deps.get\n"
  end

  test "the job laws fetches its deps in a step before the step of mix test --only laws" do
    steps = jobs()["laws"]["steps"]
    fetch = Enum.find_index(steps, &(runs(&1) =~ "mix deps.get"))
    laws = Enum.find_index(steps, &(runs(&1) =~ "mix test --only laws"))
    assert fetch && laws
    assert fetch < laws
    refute runs(Enum.at(steps, laws)) =~ "mix deps.get"
  end

  test "Code Scan skips Hex and the deps on an exact hit" do
    [job] =
      ".gitea/workflows/code-scan.yml"
      |> YamlElixir.read_from_file!()
      |> Map.fetch!("jobs")
      |> Map.values()

    for step <- ran(job, "true"), command <- @network do
      refute runs(step) =~ command,
             "Code Scan runs #{command} when its cache holds the deps of mix.lock"
    end
  end

  defp jobs, do: @workflow |> YamlElixir.read_from_file!() |> Map.fetch!("jobs")

  defp runs(step), do: step["run"] || ""

  defp deps_cache(job) do
    cache = Enum.find(job["steps"], &(&1["id"] == "deps"))

    assert cache && cache["uses"] == "actions/cache@v3",
           "#{@workflow}: no cache step with the id deps"

    cache
  end

  # The steps of `job` that the runner runs on a pull request that changes code, when the deps cache sets cache-hit to
  # `hit`, and each earlier step passed.
  defp ran(job, hit) do
    context = %{
      "steps.changes.outputs.code" => "true",
      "steps.deps.outputs.cache-hit" => hit,
      "github.repository" => "dendral/conductor"
    }

    Enum.filter(job["steps"], &if?(&1["if"], context))
  end

  # The `if:` of a step, as the runner reads it: terms joined by &&, each a compare of a value with a string, or a
  # status call. A value that the context lacks is the empty string.
  defp if?(nil, _context), do: true

  defp if?(condition, context) do
    condition
    |> String.split("&&")
    |> Enum.map(&String.trim/1)
    |> Enum.all?(fn term ->
      case Regex.run(~r/^([\w.-]+)\s*(==|!=)\s*'([^']*)'\z/, term) do
        [_term, value, "==", literal] -> Map.get(context, value, "") == literal
        [_term, value, "!=", literal] -> Map.get(context, value, "") != literal
        nil when term in ["always()", "success()"] -> true
        nil when term in ["failure()", "cancelled()"] -> false
      end
    end)
  end

  # A stand-in mix whose first `fails` calls fail as run 19927 failed, and a stand-in sleep that does not wait. Both
  # write each call to the file log next to `bin`.
  defp stand_ins(tmp, fails) do
    bin = Path.join(tmp, "bin")
    log = Path.join(tmp, "log")
    File.mkdir_p!(bin)
    arg = <<36>> <> "*"

    File.write!(Path.join(bin, "mix"), """
    #!/bin/sh
    echo "mix #{arg}" >> #{log}
    if [ "`grep -c '^mix' #{log}`" -le #{fails} ]; then
      echo '{:failed_connect, [{:to_address, {~c"repo.hex.pm", 443}}, {:inet, [:inet], :closed}]}'
      exit 1
    fi
    """)

    File.write!(Path.join(bin, "sleep"), "#!/bin/sh\necho \"sleep #{arg}\" >> #{log}\n")
    for name <- ["mix", "sleep"], do: File.chmod!(Path.join(bin, name), 0o755)
    bin
  end

  # Runs the run text of a deps step as the runner does, with the stand-ins first on the PATH.
  defp fetch(run, bin), do: PrQa.sh(run, env: [{"PATH", bin <> ":" <> System.get_env("PATH")}])
end
