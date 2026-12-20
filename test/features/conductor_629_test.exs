defmodule Conductor.Features.Conductor629Test do
  # dendral/conductor#629: CI spends Lean time only on a change that can break a law. The scenarios run the real steps
  # "Code changed?" and "Broken-copy inputs changed?" of the job law-mutants of .gitea/workflows/pr-qa.yml. ExUnit's own
  # filter picks the law tests that each `mix test` line runs. The last scenario counts the work of a made-up slow slide
  # with test/visual/slide_trace.mjs, the reader of test/visual/side_menu.spec.mjs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-629.feature"

  alias Conductor.LawTests
  alias Conductor.MenuBrowser
  alias Conductor.PrQa

  @moduletag :tmp_dir

  @workflow ".gitea/workflows/pr-qa.yml"

  # The files that change for many Cards and never change a broken copy (conductor#629).
  @not_inputs ~w(mix.exs mix.lock flake.nix flake.lock .gitea/workflows/pr-qa.yml)

  # The condition of each step of the job law-mutants after the step of its inputs.
  @run_mutants "steps.mutants.outputs.run == 'true'"

  # Scenario: A Card that leaves the core alone skips the broken copies

  defgiven ~r/^a pull request changes mix\.exs and a file under lib\/conductor_web\z/, _, %{
    tmp_dir: tmp
  } do
    {:ok,
     %{
       ci: PrQa.pull_request_clone!(tmp, ["mix.exs", "lib/conductor_web/router.ex"]),
       event: "pull_request"
     }}
  end

  defwhen ~r/^PR QA runs\z/, _, %{ci: ci, tmp_dir: tmp, event: event} do
    changes = PrQa.code_changed!(ci, tmp, "law-mutants")
    assert changes["code"] == "true"
    {:ok, %{mutants: PrQa.mutants_step!(ci, tmp, event, changes["base"])}}
  end

  defthen ~r/^the job laws runs the laws with no broken copy\z/, _, _state do
    laws = PrQa.step!("laws", "The laws")
    {run, skipped} = Enum.split_with(LawTests.all(), &LawTests.runs?(&1, laws))

    assert Enum.any?(run, &(&1.name == "Lean checks the proof of each law of the CommandPicker"))
    assert Enum.any?(run, &(&1.kind == :property))
    assert Enum.filter(run, & &1.broken?) == []
    assert Enum.any?(skipped, & &1.broken?)
  end

  defthen ~r/^the job law-mutants reports a pass with no test run\z/, _, %{mutants: mutants} do
    assert mutants["run"] == "false"

    # The job runs, so the gate reads a pass, not a skip. Each step after the step of the inputs skips.
    job = jobs()["law-mutants"]
    # <<36>> is the dollar sign.
    assert job["if"] == <<36>> <> "{{ !cancelled() }}"
    assert "law-mutants" in jobs()["test"]["needs"]

    assert PrQa.step!("test", "Every part passed") =~
             "law-mutants " <> <<36>> <> "{{ needs.law-mutants.result }}"

    later = Enum.drop_while(job["steps"], &(&1["id"] != "mutants")) |> tl()
    assert later != []

    for step <- later do
      assert step["if"] =~ @run_mutants,
             "#{@workflow}: the step #{inspect(step["name"] || step["uses"])} of law-mutants runs with no changed input"
    end

    # No INPUTS line names a file that changes for many Cards.
    inputs = String.split(mutants_inputs())
    assert Enum.filter(inputs, &(&1 in @not_inputs)) == []
  end

  # Scenario: A Card that changes the core runs the broken copies

  defgiven ~r/^a pull request changes lib\/conductor\/core\/stops\.ex\z/, _, %{tmp_dir: tmp} do
    {:ok,
     %{ci: PrQa.pull_request_clone!(tmp, ["lib/conductor/core/stops.ex"]), event: "pull_request"}}
  end

  defthen ~r/^the job law-mutants runs every broken-copy test\z/, _, %{mutants: mutants} do
    assert mutants["run"] == "true"

    step = Enum.find(PrQa.steps!("law-mutants"), &(&1["name"] == "The broken copies"))
    assert step["if"] =~ @run_mutants
    {run, skipped} = Enum.split_with(LawTests.all(), &LawTests.runs?(&1, step["run"]))

    assert length(run) >= 11
    assert Enum.all?(run, & &1.broken?)
    assert Enum.filter(skipped, & &1.broken?) == []
  end

  # Scenario: The nightly run runs every broken copy

  defgiven ~r/^the schedule starts PR QA on master at 08:00 UTC\z/, _, %{tmp_dir: tmp} do
    assert YamlElixir.read_from_file!(@workflow)["on"]["schedule"] == [%{"cron" => "0 8 * * *"}]
    {:ok, %{ci: PrQa.master_clone!(tmp), event: "schedule"}}
  end

  # Scenario: A slow runner does not fail the side-menu test

  defgiven ~r/^the runner is busy, and the side-menu slide ends after 520 ms\z/, _, _state do
    {:ok, %{trace: MenuBrowser.slide_trace(520)}}
  end

  defwhen ~r/^the side-menu test runs\z/, _, %{trace: trace} do
    # The browser test reads each slide with slide_trace.mjs, and asserts only its work.
    spec = File.read!("test/visual/side_menu.spec.mjs")
    assert spec =~ ~s(import { slideWork } from "./slide_trace.mjs")
    {:ok, %{work: MenuBrowser.slide_work(trace)}}
  end

  defthen ~r/^the test passes when the slide has no long task and no layout\z/, _, %{work: work} do
    assert work == %{"marks" => true, "longTasks" => [], "layouts" => 0}

    # The same slow slide fails on real work.
    assert MenuBrowser.slide_work(MenuBrowser.slide_trace(520, long_task: 80))["longTasks"] == [
             80
           ]

    assert MenuBrowser.slide_work(MenuBrowser.slide_trace(520, [:layout]))["layouts"] == 1
  end

  defp jobs, do: YamlElixir.read_from_file!(@workflow)["jobs"]

  defp mutants_inputs do
    step = Enum.find(PrQa.steps!("law-mutants"), &(&1["id"] == "mutants"))
    step["env"]["INPUTS"]
  end
end
