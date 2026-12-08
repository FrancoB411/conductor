defmodule Conductor.Features.Conductor368Test do
  # dendral/conductor#368: the diff-cover step of PR QA compares with the master commit that the test job read at its
  # start, so a merge on master during the run never turns it red. The scenario builds a repo in a temporary folder and
  # runs the real steps of .gitea/workflows/pr-qa.yml: the step "Code changed?" and the diff-cover line of the step
  # "Changed lines are covered". It needs a diff-cover with --format on the PATH: tagged diff_cover, so `mix test`
  # leaves it out, and that CI step installs diff-cover and runs `mix test --only diff_cover`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-368.feature"

  @moduletag :tmp_dir
  @moduletag :diff_cover

  @workflow ".gitea/workflows/pr-qa.yml"
  @git_env [
    {"GIT_AUTHOR_NAME", "ci"},
    {"GIT_AUTHOR_EMAIL", "ci@example.com"},
    {"GIT_COMMITTER_NAME", "ci"},
    {"GIT_COMMITTER_EMAIL", "ci@example.com"}
  ]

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
    output = Path.join(tmp, "github_output")

    {out, code} =
      System.cmd("bash", ["-e", "-c", step!("Code changed?")],
        cd: ci,
        env: [{"GITHUB_OUTPUT", output}],
        stderr_to_stdout: true
      )

    assert code == 0, out

    outputs =
      for line <- output |> File.read!() |> String.split("\n", trim: true), into: %{} do
        [key, value] = String.split(line, "=", parts: 2)
        {key, value}
      end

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
    {out, code} = diff_cover(ci, base, 1)
    assert code == 0, out
    assert out =~ "Diff: #{base}...HEAD"
    refute out =~ "no merge base"
    {:ok, %{}}
  end

  defthen ~r/^the step passes when every changed line is covered\z/, _, %{ci: ci, base: base} do
    assert {_out, 0} = diff_cover(ci, base, 1)
    assert File.exists?(Path.join(ci, "diff-cover-report.html"))
    # A changed line with no cover still fails the step, and the step names its file.
    {out, code} = diff_cover(ci, base, 0)
    assert code != 0, out
    assert out =~ "change.py"
  end

  # Runs the diff-cover line of the step "Changed lines are covered" in `ci`, with `base` as the step output base, on a
  # cobertura report that gives `hits` to line 2 of change.py.
  defp diff_cover(ci, base, hits) do
    File.mkdir_p!(Path.join(ci, "cover"))
    File.write!(Path.join(ci, "cover/cobertura.xml"), cobertura(ci, hits))

    line =
      "Changed lines are covered"
      |> step!()
      |> String.split("\n")
      |> Enum.find(&String.starts_with?(&1, "diff-cover "))

    assert line, "the step \"Changed lines are covered\" has no diff-cover line"
    command = String.replace(line, ~r/.\{\{ steps\.changes\.outputs\.base \}\}/, base)
    System.cmd("bash", ["-e", "-c", command], cd: ci, stderr_to_stdout: true)
  end

  defp cobertura(source, hits) do
    """
    <?xml version="1.0" ?>
    <coverage line-rate="1" branch-rate="0" version="1" timestamp="1">
    <sources><source>#{source}</source></sources>
    <packages><package name="p" line-rate="1" branch-rate="0" complexity="0"><classes>
    <class name="change.py" filename="change.py" line-rate="1" branch-rate="0" complexity="0"><methods/><lines>
    <line number="1" hits="1"/><line number="2" hits="#{hits}"/>
    </lines></class></classes></package></packages>
    </coverage>
    """
  end

  # The run text of the step `name` of the job test of PR QA.
  defp step!(name) do
    steps = @workflow |> YamlElixir.read_from_file!() |> get_in(["jobs", "test", "steps"])
    step = Enum.find(steps, &(&1["name"] == name))
    assert step, "#{@workflow}: the job test has no step #{inspect(name)}"
    step["run"]
  end

  defp commit!(dir, message) do
    git!(dir, ["add", "."])
    git!(dir, ["commit", "--quiet", "-m", message])
  end

  defp git!(dir, args) do
    {out, 0} = System.cmd("git", ["-C", dir | args], env: @git_env, stderr_to_stdout: true)
    String.trim(out)
  end
end
