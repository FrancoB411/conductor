defmodule Conductor.Features.Conductor368Test do
  # dendral/conductor#368: the diff-cover step of PR QA compares with the master commit that the job suite read at its
  # start, so a merge on master during the run never turns it red. The scenario builds a repo in a temporary folder and
  # runs the real steps of .gitea/workflows/pr-qa.yml: the step "Code changed?" and the gate line of the step
  # "Changed lines are covered", which runs scripts/changed-lines-covered.exs (conductor#415). It needs a diff-cover with --format on the PATH: tagged diff_cover, so `mix test`
  # leaves it out, and that CI step installs diff-cover and runs `mix test --only diff_cover`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-368.feature"

  import Conductor.TestGit

  alias Conductor.PrQa

  @moduletag :tmp_dir
  @moduletag :diff_cover

  # Scenario: Master moves while CI runs

  defgiven ~r/^CI runs on a pull request\z/, _, %{tmp_dir: tmp} do
    work = Path.join(tmp, "work")
    origin = Path.join(tmp, "origin.git")
    ci = Path.join(tmp, "ci")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])
    File.write!(Path.join(work, "base.py"), "print(1)\n")
    commit!(work, "master")
    git!(tmp, ["clone", "--quiet", "--bare", work, origin])
    git!(work, ["remote", "add", "origin", origin])
    # The pull request adds a file of two lines.
    git!(work, ["checkout", "--quiet", "-b", "pr"])
    File.write!(Path.join(work, "change.py"), "a = 1\nb = 2\n")
    commit!(work, "pr")
    git!(work, ["push", "--quiet", "origin", "pr"])
    # CI checks out the pull request with its full history (fetch-depth: 0).
    git!(tmp, ["clone", "--quiet", origin, ci])
    git!(ci, ["checkout", "--quiet", "pr"])
    {:ok, %{work: work, ci: ci}}
  end

  defgiven ~r/^the test job read master at its start\z/, _, %{ci: ci, tmp_dir: tmp} do
    outputs = PrQa.code_changed!(ci, tmp)
    assert outputs["code"] == "true"
    assert outputs["base"] == git!(ci, ["rev-parse", "origin/master"])
    {:ok, %{base: outputs["base"]}}
  end

  # The other merge leaves a master that shares no commit with the pull request: the case of the five red runs of
  # 2026-12-08, where git found no merge base. A later read of master, as the old diff-cover step made, sees it.
  defwhen ~r/^another pull request merges into master during the run\z/, _, %{work: work, ci: ci} do
    git!(work, ["checkout", "--quiet", "--orphan", "other"])
    git!(work, ["rm", "-rqf", "."])
    File.write!(Path.join(work, "other.py"), "x = 1\n")
    commit!(work, "other")
    git!(work, ["push", "--quiet", "--force", "origin", "other:master"])
    git!(ci, ["fetch", "--quiet", "origin", "master"])
    assert {_out, 1} = System.cmd("git", ["-C", ci, "merge-base", "origin/master", "HEAD"])
    {:ok, %{}}
  end

  defthen ~r/^the diff-cover step compares with the master that the run read at its start\z/,
          _,
          %{ci: ci, base: base} do
    # The gate line of CI gives the gate the base that "Code changed?" read, and no other.
    assert PrQa.ci_gate(base) ==
             ~s(elixir scripts/changed-lines-covered.exs --compare-branch="#{base}")

    {out, code} = PrQa.diff_cover(ci, base, 1)
    assert code == 0, out
    assert out =~ "Diff: #{base}...HEAD"
    refute out =~ "no merge base"
    {:ok, %{}}
  end

  defthen ~r/^the step passes when every changed line is covered\z/, _, %{ci: ci, base: base} do
    assert {_out, 0} = PrQa.diff_cover(ci, base, 1)
    assert File.exists?(Path.join(ci, "diff-cover-report.html"))
    # A changed line with no cover still fails the step, and the step names its file.
    {out, code} = PrQa.diff_cover(ci, base, 0)
    assert code != 0, out
    assert out =~ "change.py"
  end
end
