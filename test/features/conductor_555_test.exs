defmodule Conductor.Features.Conductor555Test do
  # dendral/conductor#555: a new push cancels the old run of its pull request, a re-run of an old commit never cancels
  # the run of a newer commit, and Code Scan skips its scans on a text-only push. The first two scenarios evaluate the
  # concurrency group that each workflow on pull_request declares, for a first run and for a re-run. The pull request of
  # conductor#555 gives the run ids that show Gitea does the same. The third runs the real step "Code changed?" of Code
  # Scan in a repo in a temporary folder.
  # This file holds no dollar sign: Gitea's fill changes each one in test/**. @d is the dollar sign.
  use Cabbage.Feature, async: true, file: "conductor-555.feature"

  import Conductor.TestGit

  alias Conductor.PrQa

  @moduletag :tmp_dir

  @d "\x24"

  # The shared group: the pull request on a first run, and the pull request and its head commit on a re-run.
  @shared "#{@d}{{ gitea.workflow }}-#{@d}{{ gitea.event_name }}-#{@d}{{ gitea.ref }}#{@d}{{ gitea.run_attempt > 1 && " <>
            "format('-{0}', gitea.event.pull_request.head.sha) || '' }}"

  @code_scan ".gitea/workflows/code-scan.yml"
  @lint "Every workflow must declare concurrency (cancel-in-progress)"

  @a "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  @b "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

  # Scenario: A new push cancels the old run

  defgiven ~r/^PR QA runs on commit A of a pull request\z/, _, _state do
    {:ok, %{workflows: pull_request_workflows()}}
  end

  defwhen ~r/^the Engineer pushes commit B to the same pull request\z/, _, %{workflows: workflows} do
    {:ok, %{groups: for({path, w} <- workflows, do: {path, w, group(w, @a, 1), group(w, @b, 1)})}}
  end

  defthen ~r/^Gitea cancels the run of commit A and runs commit B\z/, _, %{groups: groups} do
    for {path, workflow, a, b} <- groups do
      assert a == b, "#{path}: a push of commit B has another group than the run of commit A"

      assert workflow["concurrency"]["cancel-in-progress"] == true,
             "#{path}: no cancel-in-progress"
    end
  end

  # Scenario: A re-run of an old commit leaves the newer run alone

  defgiven ~r/^the run of commit B of a pull request is queued or in progress\z/, _, _state do
    {:ok, %{workflows: pull_request_workflows()}}
  end

  defwhen ~r/^somebody re-runs the run of the older commit A\z/, _, %{workflows: workflows} do
    {:ok, %{groups: for({path, w} <- workflows, do: {path, group(w, @b, 1), group(w, @a, 2)})}}
  end

  defthen ~r/^the run of commit B goes on and is not cancelled\z/, _, %{groups: groups} do
    for {path, b, rerun_of_a} <- groups do
      assert b != rerun_of_a,
             "#{path}: a re-run of commit A joins the group of the run of commit B"

      assert rerun_of_a =~ @a, "#{path}: the group of a re-run does not name its own commit"
    end
  end

  # Scenario: Code Scan skips a text-only push

  defgiven ~r/^a pull request that changes only Markdown, guides or docs\z/, _, %{tmp_dir: tmp} do
    {:ok, %{clone: branch!(tmp, ["README.md", "guides/start.md", "docs/a.txt"])}}
  end

  defwhen ~r/^Code Scan runs\z/, _, %{clone: clone, tmp_dir: tmp} do
    {:ok, %{outputs: code_changed!(clone, tmp)}}
  end

  defthen ~r/^it skips the cache, deps, Sobelow, the audits and the self-check, and reports success\z/,
          _,
          %{outputs: outputs} do
    assert outputs["code"] == "false"

    gated = code_scan_steps() |> after_code_changed() |> Enum.map(&label/1)

    for wanted <- [
          "actions/cache@v3",
          "mix local.hex",
          "mix deps.get",
          "mix sobelow",
          "mix deps.audit",
          "mix hex.audit",
          "scripts/code-scan-selfcheck.sh"
        ] do
      assert Enum.any?(gated, &(&1 =~ wanted)),
             "#{@code_scan}: #{wanted} runs on a text-only push"
    end

    # The job still reports, so its required check passes: no `paths-ignore` stops the workflow, and a job waits only
    # on the image job, and runs also when it fails (conductor#589).
    refute File.read!(@code_scan) =~ ~r/paths(-ignore)?:/

    for {name, job} <- code_scan_jobs(), job["needs"] do
      assert job["needs"] == "image",
             "#{@code_scan}: the job #{name} waits on another job than image"

      assert job["if"] == "#{@d}{{ !cancelled() }}",
             "#{@code_scan}: the job #{name} skips when the image job fails"
    end
  end

  test "each step of Code Scan after the step Code changed? runs only for a code change" do
    for step <- after_code_changed(code_scan_steps()) do
      assert (step["if"] || "") =~ "steps.changes.outputs.code == 'true'",
             "#{@code_scan}: the step #{label(step)} runs on a text-only push"
    end
  end

  test "Code Scan runs its scans for a code change", %{tmp_dir: tmp} do
    clone = branch!(tmp, ["README.md", "lib/a.ex"])
    assert code_changed!(clone, tmp)["code"] == "true"
  end

  test "Code Scan reads master once, as the step Code changed? of PR QA does" do
    assert code_scan_step!("Code changed?")["run"] == PrQa.step!("checks", "Code changed?")
    checkout = Enum.find(code_scan_steps(), &(&1["uses"] == "actions/checkout@v4"))
    assert checkout["with"]["fetch-depth"] == 0
  end

  # The lint step "Every workflow must declare concurrency" of PR QA keeps the shared group.

  test "the lint step passes on the workflows of the repo" do
    assert {_out, 0} = PrQa.sh(PrQa.step!("lint-workflows", @lint))
  end

  test "the lint step fails and names a workflow on pull_request with another group", %{
    tmp_dir: tmp
  } do
    old = "#{@d}{{ gitea.workflow }}-#{@d}{{ gitea.event_name }}-#{@d}{{ gitea.ref }}"

    write_workflows!(tmp, %{
      "good.yml" => workflow("pull_request", @shared),
      "old.yml" => workflow("pull_request", old),
      "push.yml" => workflow("push", old)
    })

    {out, code} = PrQa.sh(PrQa.step!("lint-workflows", @lint), cd: tmp)
    assert code == 1, out
    assert out =~ "old.yml"
    refute out =~ "good.yml"
    refute out =~ "push.yml"
  end

  test "the lint step fails and names a workflow with no concurrency", %{tmp_dir: tmp} do
    write_workflows!(tmp, %{
      "good.yml" => workflow("pull_request", @shared),
      "none.yml" => "on:\n  push:\n"
    })

    {out, code} = PrQa.sh(PrQa.step!("lint-workflows", @lint), cd: tmp)
    assert code == 1, out
    assert out =~ "none.yml"
    refute out =~ "good.yml"
  end

  # Each workflow on pull_request, as {path, map}. YAML reads the key `on` as true, so a line finds the event.
  defp pull_request_workflows do
    workflows =
      for path <- Path.wildcard(".gitea/workflows/*.{yml,yaml}"),
          text = File.read!(path),
          text =~ ~r/^  pull_request:/m,
          do: {path, YamlElixir.read_from_string!(text)}

    assert length(workflows) >= 3
    workflows
  end

  # The group of the run of `workflow` on the head commit `sha`, at attempt `attempt`, as Gitea fills it. It knows
  # only the terms of the shared group, and fails on any other term.
  defp group(workflow, sha, attempt) do
    text = workflow["concurrency"]["group"]

    assert text == @shared,
           "the group #{inspect(text)} is not the shared group #{inspect(@shared)}"

    Regex.replace(~r/\x24\{\{ (.*?) \}\}/, text, fn _match, term ->
      term(term, workflow, sha, attempt)
    end)
  end

  defp term("gitea.workflow", workflow, _sha, _attempt), do: workflow["name"]
  defp term("gitea.event_name", _workflow, _sha, _attempt), do: "pull_request"
  defp term("gitea.ref", _workflow, _sha, _attempt), do: "refs/pull/7/head"

  defp term(
         "gitea.run_attempt > 1 && format('-{0}', gitea.event.pull_request.head.sha) || ''",
         _workflow,
         sha,
         attempt
       ),
       do: if(attempt > 1, do: "-" <> sha, else: "")

  defp workflow(event, group),
    do:
      "name: W\non:\n  #{event}:\n\nconcurrency:\n  group: #{group}\n  cancel-in-progress: true\n"

  defp write_workflows!(tmp, files) do
    dir = Path.join(tmp, ".gitea/workflows")
    File.mkdir_p!(dir)
    for {name, text} <- files, do: File.write!(Path.join(dir, name), text)
  end

  defp code_scan_jobs, do: @code_scan |> YamlElixir.read_from_file!() |> Map.fetch!("jobs")

  defp code_scan_steps, do: code_scan_jobs() |> Map.fetch!("code-scan") |> Map.fetch!("steps")

  defp code_scan_step!(name) do
    step = Enum.find(code_scan_steps(), &(&1["name"] == name))
    assert step, "#{@code_scan}: no step #{inspect(name)}"
    step
  end

  defp after_code_changed(steps) do
    index = Enum.find_index(steps, &(&1["name"] == "Code changed?"))
    assert index, "#{@code_scan}: no step Code changed?"
    Enum.drop(steps, index + 1)
  end

  defp label(step),
    do: Enum.join([step["name"], step["uses"], step["run"]] |> Enum.reject(&is_nil/1), " ")

  # A repo whose master holds a code file, and a clone on a branch that changes each file of `changed`.
  defp branch!(tmp, changed) do
    work = Path.join(tmp, "work")
    origin = Path.join(tmp, "origin.git")
    clone = Path.join(tmp, "clone")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])
    File.mkdir_p!(Path.join(work, "lib"))
    File.write!(Path.join(work, "lib/app.ex"), "# app\n")
    commit!(work, "master")
    git!(tmp, ["clone", "--quiet", "--bare", work, origin])
    git!(tmp, ["clone", "--quiet", origin, clone])
    git!(clone, ["checkout", "--quiet", "-b", "engineer/1-change"])

    for path <- changed do
      File.mkdir_p!(Path.dirname(Path.join(clone, path)))
      File.write!(Path.join(clone, path), "# changed\n")
    end

    commit!(clone, "branch")
    clone
  end

  # Runs the step "Code changed?" of Code Scan in `clone`, and returns its outputs.
  defp code_changed!(clone, tmp),
    do: PrQa.outputs!(code_scan_step!("Code changed?")["run"], clone, tmp)
end
