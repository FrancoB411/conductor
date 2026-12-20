defmodule Conductor.Features.Conductor613Test do
  # dendral/conductor#613: CI ends its work in about 7 minutes. The scenarios read the jobs and the trigger of
  # .gitea/workflows/pr-qa.yml. They evaluate the LAW_CASES of the job laws for each event. They run the real steps
  # "Code changed?" and "Broken-copy inputs changed?", and the real step of the gate job test. ExUnit's own filter
  # picks the law tests that the step "The laws" runs.
  # The scenario "A valid push reaches production within 10 minutes" is a smoke check after the deploy. The TechLead
  # reads the times of the next 5 merges.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-613.feature"

  import Conductor.TestGit

  alias Conductor.Core.Measures
  alias Conductor.E2eParts
  alias Conductor.LawCases
  alias Conductor.PrQa

  @moduletag :tmp_dir

  @workflow ".gitea/workflows/pr-qa.yml"

  # Scenario: A pull request runs at most 200 cases of each law

  defgiven ~r/^a law that names 2,000 cases\z/, _, _state do
    {:ok, %{full: 2_000}}
  end

  defwhen ~r/^CI runs the job laws on a pull request\z/, _, _state do
    assert Map.has_key?(workflow()["on"], "pull_request")
    {:ok, %{law_cases: law_cases("pull_request")}}
  end

  defthen ~r/^StreamData runs 200 cases of that law\z/, _, %{full: full, law_cases: law_cases} do
    assert LawCases.max_runs(full, law_cases) == 200
    # A law that names fewer cases keeps its count.
    assert LawCases.max_runs(100, law_cases) == 100
    assert LawCases.summary(law_cases) =~ "at most 200 cases"
  end

  # Scenario: The nightly run of master runs the full law cases

  defwhen ~r/^the nightly schedule starts PR QA on master\z/, _, %{tmp_dir: tmp} do
    # Gitea starts a schedule on the default branch, master, at 08:00 UTC, when no Engineer runs.
    assert workflow()["on"]["schedule"] == [%{"cron" => "0 8 * * *"}]

    # No job skips the nightly run: each runs always, or unless the run is cancelled. <<36>> is the dollar sign.
    for {name, job} <- jobs() do
      assert job["if"] in [nil, "always()", <<36>> <> "{{ !cancelled() }}"],
             "#{@workflow}: the job #{name} has the condition #{inspect(job["if"])}, which may skip the nightly run"
    end

    # On master, the step "Code changed?" of the job laws finds no changed file, so it runs every check.
    assert PrQa.code_changed!(master_clone(tmp), tmp, "laws")["code"] == "true"

    {:ok, %{law_cases: law_cases("schedule")}}
  end

  defthen ~r/^StreamData runs 2,000 cases of that law\z/, _, %{full: full, law_cases: law_cases} do
    assert LawCases.max_runs(full, law_cases) == 2_000
    assert LawCases.summary(law_cases) =~ "full case count"
  end

  # Scenario: A red nightly run shows on master

  defgiven ~r/^a rare case breaks a law on master\z/, _, _state do
    {:ok, %{results: %{"laws" => "failure"}}}
  end

  defwhen ~r/^the nightly run of the job laws fails\z/, _, %{results: results} do
    # The nightly run is the schedule of PR QA, and the job laws fails in it.
    assert workflow()["on"]["schedule"] == [%{"cron" => "0 8 * * *"}]
    assert law_cases("schedule") == "full"
    gate = jobs()["test"]
    assert "laws" in gate["needs"]
    assert gate["if"] == "always()"
    {:ok, %{gate: PrQa.gate(PrQa.step!("test", "Every part passed"), results)}}
  end

  defthen ~r/^Gitea shows a red status on the newest commit of master\z/, _, %{
    gate: {output, code}
  } do
    # The nightly run checks out the newest commit of master, so Gitea writes the status of each job on that commit.
    assert code == 1
    assert output =~ "laws (failure)"
  end

  defthen ~r/^the change failure rate of the Reliability tray counts that commit as red\z/,
          _,
          _state do
    # Gitea combines the statuses of the commit: one red status makes the merge commit red.
    from = ~U[2026-12-20 00:00:00Z]

    measures =
      Measures.compute(%{
        from: from,
        to: DateTime.add(from, 86_400),
        merges: [%{card: "conductor#613", merged_at: DateTime.add(from, 3600), ci: "failure"}],
        starts: %{},
        stops: [],
        delays: [],
        owner_messages: []
      })

    assert Enum.find(measures, &(&1.name == "change_failure_rate")).value == 1.0
  end

  # Scenario: A pull request that changes no input of the broken-copy tests skips them

  defgiven ~r/^a pull request that changes no file of the broken-copy inputs\z/, _, %{
    tmp_dir: tmp
  } do
    {:ok, %{ci: pull_request_clone(tmp, "lib/conductor_web/live/progress_live.ex")}}
  end

  defwhen ~r/^CI runs the job laws on it\z/, _, %{ci: ci, tmp_dir: tmp} do
    base = PrQa.code_changed!(ci, tmp, "laws")["base"]
    {:ok, %{only: mutants_step!(ci, tmp, "pull_request", base)["only"]}}
  end

  defthen ~r/^the job runs the Lean proofs of the real code and the properties, and no broken-copy test\z/,
          _,
          %{only: only} do
    assert only == ""
    {run, skipped} = Enum.split_with(law_tests(), &runs?(&1, only))

    assert Enum.any?(run, &(&1.name == "Lean checks the proof of each law of the CommandPicker"))
    assert Enum.any?(run, &(&1.kind == :property))
    assert Enum.filter(run, & &1.broken?) == []
    assert Enum.any?(skipped, & &1.broken?)
  end

  # Scenario: A pull request that changes an input of the broken-copy tests runs them

  defgiven ~r/^a pull request that changes lib\/conductor\/core\/stops\.ex\z/, _, %{tmp_dir: tmp} do
    {:ok, %{ci: pull_request_clone(tmp, "lib/conductor/core/stops.ex")}}
  end

  defthen ~r/^the job runs every broken-copy test\z/, _, %{only: only, ci: ci, tmp_dir: tmp} do
    assert only == "--only law_mutants"
    broken = Enum.filter(law_tests(), & &1.broken?)
    assert length(broken) >= 11
    assert Enum.reject(broken, &runs?(&1, only)) == []

    # The nightly run runs them for any diff, also none.
    assert mutants_step!(ci, tmp, "schedule", "HEAD")["only"] == only
  end

  # Scenario: The two browser parts take about the same time

  defgiven ~r/^the measured time of each end-to-end test file\z/, _, _state do
    seconds = E2eParts.seconds()

    for file <- Map.keys(seconds),
        do:
          assert(
            file in E2eParts.all_test_files(),
            "#{file} has a measured time and is no test file"
          )

    {:ok, %{seconds: seconds}}
  end

  defwhen ~r/^CI splits the files into the parts 1 and 2\z/, _, %{seconds: seconds} do
    parts =
      for number <- E2eParts.numbers(),
          into: %{},
          do:
            {number,
             number |> E2eParts.files() |> Enum.map(&Map.get(seconds, &1, 0)) |> Enum.sum()}

    {:ok, %{parts: parts}}
  end

  defthen ~r/^the two parts differ by less than 1 minute\z/, _, %{parts: %{1 => one, 2 => two}} do
    assert abs(one - two) < 60,
           "part 1 takes #{one} s and part 2 takes #{two} s: move a file of E2eParts.first/0"
  end

  defp workflow, do: YamlElixir.read_from_file!(@workflow)

  defp jobs, do: workflow()["jobs"]

  # The LAW_CASES of the job laws for the event `event`. The test reads only the form
  # `<dollar>{{ gitea.event_name == '<event>' && '<a>' || '<b>' }}`. It fails any other form. So a change that the test
  # cannot read never passes.
  defp law_cases(event) do
    value = jobs()["laws"]["env"]["LAW_CASES"]

    case Regex.run(~r/^.\{\{ gitea\.event_name == '(\w+)' && '(\w+)' \|\| '(\w+)' \}\}\z/, value) do
      [_, ^event, chosen, _other] ->
        chosen

      [_, _event, _chosen, other] ->
        other

      nil ->
        flunk(
          "#{@workflow}: the LAW_CASES of the job laws has a form this test cannot read: #{value}"
        )
    end
  end

  # A clone of a repo whose HEAD is the newest commit of master, as the nightly run checks it out.
  defp master_clone(tmp) do
    work = Path.join(tmp, "work")
    origin = Path.join(tmp, "origin.git")
    ci = Path.join(tmp, "ci")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])
    File.write!(Path.join(work, "app.ex"), "1\n")
    commit!(work, "master")
    git!(tmp, ["clone", "--quiet", "--bare", work, origin])
    git!(tmp, ["clone", "--quiet", origin, ci])
    ci
  end

  # A clone whose HEAD is a pull request that changes the file `path` of master.
  defp pull_request_clone(tmp, path) do
    ci = master_clone(tmp)
    git!(ci, ["checkout", "--quiet", "-b", "engineer/613-x"])
    file = Path.join(ci, path)
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, "changed\n")
    commit!(ci, "change " <> path)
    ci
  end

  # Runs the real step "Broken-copy inputs changed?" of the job laws in the clone `ci`, with its env.
  defp mutants_step!(ci, tmp, event, base) do
    step = Enum.find(PrQa.steps!("laws"), &(&1["name"] == "Broken-copy inputs changed?"))
    env = [{"EVENT", event}, {"BASE", base}, {"INPUTS", step["env"]["INPUTS"]}]
    PrQa.outputs!(step["run"], ci, tmp, env)
  end

  # True when `mix test --only laws <only>`, the step "The laws", runs the test `test`. ExUnit's own filter decides.
  defp runs?(test, only) do
    assert PrQa.step!("laws", "The laws") =~
             "mix test --only laws " <> <<36>> <> "{{ steps.mutants.outputs.only }}"

    {opts, _args, _invalid} =
      OptionParser.parse(["--only", "laws" | String.split(only)], strict: [only: :keep])

    include = for {:only, tag} <- opts, do: String.to_existing_atom(tag)
    # ExUnit tags each test :test, and `--only` excludes :test.
    ExUnit.Filters.eval(include, [:test], Map.put(test.tags, :test, true), []) == :ok
  end

  # Each test of test/laws/ and each scenario of conductor#64, with its tags and whether it builds a broken copy.
  defp law_tests do
    exs =
      for file <- ["test/features/conductor_64_test.exs" | Path.wildcard("test/laws/*_test.exs")],
          test <- exs_tests(file),
          do: test

    exs ++ feature_scenarios("test/features/conductor-64.feature")
  end

  defp exs_tests(file) do
    {:defmodule, _, [_name, [do: {:__block__, _, body}]]} =
      file |> File.read!() |> Code.string_to_quoted!()

    {tests, _module_tags, _tags} = Enum.reduce(body, {[], %{}, %{}}, &read_node/2)
    tests
  end

  # Reads one line of a test module: a module tag, a test tag, or a test with the tags before it.
  defp read_node({:@, _, [{:moduletag, _, [tag]}]}, {tests, module_tags, tags}),
    do: {tests, Map.merge(module_tags, tag_map(tag)), tags}

  defp read_node({:@, _, [{:tag, _, [tag]}]}, {tests, module_tags, tags}),
    do: {tests, module_tags, Map.merge(tags, tag_map(tag))}

  defp read_node({kind, _, [name | _]} = node, {tests, module_tags, tags})
       when kind in [:test, :property] and is_binary(name) do
    test = %{name: name, kind: kind, tags: Map.merge(module_tags, tags), broken?: broken?(node)}
    {[test | tests], module_tags, %{}}
  end

  defp read_node(_node, acc), do: acc

  defp tag_map(tag) when is_atom(tag), do: %{tag => true}
  defp tag_map(tags) when is_list(tags), do: Map.new(tags)

  defp broken?(node) do
    {_node, found} =
      Macro.prewalk(node, false, fn
        {{:., _, [_module, :verify_broken]}, _, _} = call, _found -> {call, true}
        other, found -> {other, found}
      end)

    found
  end

  # The scenarios of a feature file with their tags. The scenario "A broken law fails CI" builds a broken copy: its
  # step calls Laws.verify_broken/2 (test/features/conductor_64_test.exs).
  defp feature_scenarios(file) do
    {scenarios, _tags} =
      file
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reduce({[], %{}}, fn
        "@" <> tags, {scenarios, _tags} ->
          {scenarios, Map.new(String.split(tags, " @"), &{String.to_atom(&1), true})}

        "Scenario: " <> name, {scenarios, tags} ->
          scenario = %{
            name: name,
            kind: :scenario,
            tags: tags,
            broken?: name == "A broken law fails CI"
          }

          {[scenario | scenarios], %{}}

        _line, acc ->
          acc
      end)

    scenarios
  end
end
