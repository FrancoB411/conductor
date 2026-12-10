defmodule Conductor.ChangedLinesGateTest do
  # conductor#415: `mix precommit` and the CI step "Changed lines are covered" run the one changed-line gate,
  # scripts/changed-lines-covered.exs. These checks read the alias, the workflow, the script and flake.nix; the
  # scenarios of test/features/conductor_415_test.exs run the gate with diff-cover.
  use ExUnit.Case, async: true

  alias Conductor.PrQa

  @script "scripts/changed-lines-covered.exs"

  defp precommit, do: Mix.Project.config()[:aliases][:precommit]

  test "mix precommit runs the suite once, with coverage, and then the changed-line gate" do
    runs = Enum.filter(precommit(), &(&1 =~ ~r/^(test|coveralls)|changed-lines-covered/))

    assert runs == [
             "test.partitions --cover",
             "cmd elixir #{@script} --compare-branch=origin/master"
           ]
  end

  test "the gate compares with origin/master and reads no master itself" do
    assert PrQa.precommit_gate() == "elixir #{@script} --compare-branch=origin/master"
    refute File.read!(@script) =~ ~r/\bfetch\b/
  end

  test "the CI step runs the gate with the base of the step Code changed?, and keeps its own install" do
    step = PrQa.step!("suite", "Changed lines are covered")
    assert step =~ "pip install --break-system-packages diff-cover"
    assert PrQa.ci_gate("BASE") == ~s(elixir #{@script} --compare-branch="BASE")
  end

  test "the script holds the one diff-cover command line, so the alias and the workflow cannot drift" do
    script = File.read!(@script)
    assert script =~ ~s("--fail-under=100", "--format", "html:" <> html)

    workflows = ".gitea/workflows/*.yml" |> Path.wildcard() |> Enum.map(&File.read!/1)

    for text <- [Enum.join(precommit(), "\n") | workflows] do
      # A comment that explains the flags is no command line.
      text = Regex.replace(~r/^\s*#.*$/m, text, "")
      refute text =~ ~r/^\s*(cmd\s+)?diff-cover\s/m, "a diff-cover line outside #{@script}"
      refute text =~ "--fail-under", "a diff-cover flag outside #{@script}"
    end
  end

  test "the devShell of flake.nix holds diff-cover" do
    packages =
      Regex.run(~r/^\s*packages = \[([^\]]*)\]/m, File.read!("flake.nix"),
        capture: :all_but_first
      )

    assert [list] = packages
    assert "pkgs.python3Packages.diff-cover" in String.split(list)
  end

  test "the gate refuses a run with no base, so it never compares with a default branch" do
    {out, code} = System.cmd("elixir", [@script], stderr_to_stdout: true)
    assert code == 2
    assert out =~ "usage:"
  end
end
