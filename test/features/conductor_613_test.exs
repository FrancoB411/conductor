defmodule Conductor.Features.Conductor613Test do
  # dendral/conductor#613: CI ends its work in about 7 minutes. The scenarios read the jobs and the trigger of
  # .gitea/workflows/pr-qa.yml. They evaluate the LAW_CASES of the job laws for each event. They run the real steps
  # "Code changed?" and "Broken-copy inputs changed?". ExUnit's own filter picks the law tests that
  # the steps "The laws" and "The broken copies" run. Since conductor#629 the job law-mutants holds the step of the
  # inputs and runs the broken copies.
  # The scenario "A valid push reaches production within 10 minutes" is a smoke check after the deploy. The TechLead
  # reads the times of the next 5 merges.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-613.feature"

  alias Conductor.Core.Measures
  alias Conductor.E2eParts
  alias Conductor.LawCases
  alias Conductor.LawTests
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

    # No job skips the nightly run: each runs unless the run is cancelled. <<36>> is the dollar sign.
    for {name, job} <- jobs() do
      assert job["if"] in [nil, <<36>> <> "{{ !cancelled() }}"],
             "#{@workflow}: the job #{name} has the condition #{inspect(job["if"])}, which may skip the nightly run"
    end

    # On master, the step "Code changed?" of the job laws finds no changed file, so it runs every check.
    assert PrQa.code_changed!(PrQa.master_clone!(tmp), tmp, "laws")["code"] == "true"

    {:ok, %{law_cases: law_cases("schedule")}}
  end

  defthen ~r/^StreamData runs 2,000 cases of that law\z/, _, %{full: full, law_cases: law_cases} do
    assert LawCases.max_runs(full, law_cases) == 2_000
    assert LawCases.summary(law_cases) =~ "full case count"
  end

  # Scenario: A red nightly run shows on master

  defgiven ~r/^a rare case breaks a law on master\z/, _, _state do
    :ok
  end

  defwhen ~r/^the nightly run of the job laws fails\z/, _, _state do
    # The nightly run is the schedule of PR QA, and the job laws fails in it.
    assert workflow()["on"]["schedule"] == [%{"cron" => "0 8 * * *"}]
    assert law_cases("schedule") == "full"

    # The job laws runs also after a failed image job, so Gitea writes its own status in each nightly run.
    assert jobs()["laws"]["if"] == <<36>> <> "{{ !cancelled() }}"
  end

  defthen ~r/^Gitea shows a red status on the newest commit of master\z/, _, _state do
    # The nightly run checks out the newest commit of master, so Gitea writes the status of each job on that commit. The
    # job laws passes only when its last step passes: no step goes on after an error.
    for step <- PrQa.steps!("laws"), do: refute(step["continue-on-error"])
    refute jobs()["laws"]["continue-on-error"]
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
        merges: [
          %{
            card: "conductor#613",
            merged_at: DateTime.add(from, 3600),
            commit: "newest",
            ci: "failure",
            jobs: %{"PR QA / laws (push)" => :failed}
          }
        ],
        starts: %{},
        stops: [],
        delays: [],
        failed_deploys: [],
        owner_messages: []
      })

    assert Enum.find(measures, &(&1.name == "change_failure_rate")).value == 1.0
  end

  # Scenario: A pull request that changes no input of the broken-copy tests skips them

  defgiven ~r/^a pull request that changes no file of the broken-copy inputs\z/, _, %{
    tmp_dir: tmp
  } do
    {:ok, %{ci: PrQa.pull_request_clone!(tmp, ["lib/conductor_web/live/progress_live.ex"])}}
  end

  defwhen ~r/^CI runs the job laws on it\z/, _, %{ci: ci, tmp_dir: tmp} do
    base = PrQa.code_changed!(ci, tmp, "law-mutants")["base"]
    {:ok, %{run: PrQa.mutants_step!(ci, tmp, "pull_request", base)["run"]}}
  end

  defthen ~r/^the job runs the Lean proofs of the real code and the properties, and no broken-copy test\z/,
          _,
          %{run: mutants} do
    assert mutants == "false"
    laws = PrQa.step!("laws", "The laws")
    {run, skipped} = Enum.split_with(LawTests.all(), &LawTests.runs?(&1, laws))

    assert Enum.any?(run, &(&1.name == "Lean checks the proof of each law of the CommandPicker"))
    assert Enum.any?(run, &(&1.kind == :property))
    assert Enum.filter(run, & &1.broken?) == []
    assert Enum.any?(skipped, & &1.broken?)
  end

  # Scenario: A pull request that changes an input of the broken-copy tests runs them

  defgiven ~r/^a pull request that changes lib\/conductor\/core\/stops\.ex\z/, _, %{tmp_dir: tmp} do
    {:ok, %{ci: PrQa.pull_request_clone!(tmp, ["lib/conductor/core/stops.ex"])}}
  end

  defthen ~r/^the job runs every broken-copy test\z/, _, %{run: mutants, ci: ci, tmp_dir: tmp} do
    assert mutants == "true"
    broken = Enum.filter(LawTests.all(), & &1.broken?)
    assert length(broken) >= 11
    copies = PrQa.step!("law-mutants", "The broken copies")
    assert Enum.reject(broken, &LawTests.runs?(&1, copies)) == []

    # The nightly run runs them for any diff, also none.
    assert PrQa.mutants_step!(ci, tmp, "schedule", "HEAD")["run"] == "true"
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
end
