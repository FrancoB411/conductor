defmodule Conductor.CoreChangeHasLawTest do
  # conductor#474: the law gate of the decision core, scripts/core-change-has-law.exs. Each test builds a repo in a
  # temporary folder, with a copy of scripts/, and runs the gate on a branch with the base master; the scenarios of
  # test/features/conductor_474_test.exs run it through the CI step.
  use ExUnit.Case, async: true

  import Conductor.TestGit

  @moduletag :tmp_dir

  @script "scripts/core-change-has-law.exs"
  @core_list "scripts/decision-core.txt"

  # Master holds each file of `changed`; the branch changes each of them, then runs the gate.
  defp gate(tmp, changed) do
    repo = Path.join(tmp, "repo")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", repo])
    File.cp_r!("scripts", Path.join(repo, "scripts"))

    for path <- changed do
      File.mkdir_p!(Path.dirname(Path.join(repo, path)))
      File.write!(Path.join(repo, path), "# #{path}\n")
    end

    commit!(repo, "master")
    git!(repo, ["checkout", "--quiet", "-b", "engineer/1-change"])
    for path <- changed, do: File.write!(Path.join(repo, path), "# changed\n", [:append])
    commit!(repo, "branch")
    System.cmd("elixir", [@script, "--compare-branch=master"], cd: repo, stderr_to_stdout: true)
  end

  test "a diff with a core file and no file of test/laws/ exits 1 and names the file", %{
    tmp_dir: tmp
  } do
    {out, code} =
      gate(tmp, ["lib/conductor/core/stops.ex", "lib/conductor/core/lifecycle/checks/ci_ended.ex"])

    assert code == 1, out
    assert out =~ "lib/conductor/core/stops.ex"
    assert out =~ "lib/conductor/core/lifecycle/checks/ci_ended.ex"
    assert out =~ "add or change a law"
  end

  test "a diff with a core file and a law file passes", %{tmp_dir: tmp} do
    {out, code} =
      gate(tmp, ["lib/conductor/core/command_picker.ex", "test/laws/command_picker_laws_test.exs"])

    assert code == 0, out
    assert out =~ "lib/conductor/core/command_picker.ex"
  end

  test "a diff with no core file passes", %{tmp_dir: tmp} do
    # A file beside the core, and a file whose name starts as a core file does, are not core.
    {out, code} =
      gate(tmp, ["lib/conductor/core/reasons.ex", "lib/conductor/core/stops_helper.ex"])

    assert code == 0, out
    assert out =~ "no law is required"
  end

  test "the gate refuses a run with no base, so it never compares with a default branch" do
    {out, code} = System.cmd("elixir", [@script], stderr_to_stdout: true)
    assert code == 2
    assert out =~ "usage:"
  end

  test "each path of the core list exists, so a rename never drops a file from the core" do
    paths =
      @core_list
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.reject(&String.starts_with?(&1, "#"))

    assert "lib/conductor/core/command_picker.ex" in paths

    for path <- paths,
        do: assert(File.exists?(path), "#{@core_list} names #{path}, which does not exist")
  end

  test "mix precommit runs the gate with the base origin/master, as CI runs it with its base" do
    assert "cmd elixir #{@script} --compare-branch=origin/master" in Mix.Project.config()[
             :aliases
           ][:precommit]
  end
end
