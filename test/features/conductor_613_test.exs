defmodule Conductor.Features.Conductor613Test do
  # dendral/conductor#613: CI ends its work in about 7 minutes. The scenarios read the jobs and the trigger of
  # .gitea/workflows/pr-qa.yml. They evaluate the LAW_CASES of the job laws for each event. They run the real step
  # "Code changed?" on master, and the real step of the gate job test.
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

  # The LAW_CASES of the job laws for the event `event`. The test evaluates the one form
  # `<dollar>{{ gitea.event_name == '<event>' && '<a>' || '<b>' }}`; any other form fails, so a change that this test
  # cannot read never passes unread.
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
end
