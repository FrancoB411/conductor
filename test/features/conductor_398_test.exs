defmodule Conductor.Features.Conductor398Test do
  # dendral/conductor#398: GitHub shows only master. The scenarios build two bare repos in a temporary folder, one for
  # Gitea and one for GitHub, clone the Gitea repo as the checkout of CI does, and run the real push step of the
  # job publish-github of .gitea/workflows/publish-github.yml. Gitea Actions decides from the workflow whether the job
  # runs; `runs?/3` applies its two rules: the `on.push` branches start the workflow, and a job runs only when each job
  # it needs passed and its `if` holds for the push.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-398.feature"

  import Conductor.TestGit

  @moduletag :tmp_dir

  @workflow ".gitea/workflows/publish-github.yml"
  @script "scripts/publish-github.exs"
  @job "publish-github"

  # Scenario: A merge to master

  defgiven ~r/^a new commit on master of dendral\/conductor\z/, _, %{tmp_dir: tmp} do
    {:ok, repos!(tmp)}
  end

  defwhen ~r/^the history scan of that push passes\z/, _, state do
    {:ok, %{run: ci_runs(state, "master", "success")}}
  end

  defthen ~r/^CI pushes that master to master of (?<repo>[\w.-]+\/[\w.-]+)\z/, %{repo: repo}, %{
    run: run,
    gitea: gitea,
    github: github
  } do
    assert run.code == 0, run.output
    assert mirror_url() == "https://github.com/" <> repo <> ".git"
    assert git!(github, ["rev-parse", "master"]) == git!(gitea, ["rev-parse", "master"])
  end

  defthen ~r/^CI deletes each other branch of (?<repo>[\w.-]+\/[\w.-]+)\z/, %{repo: repo}, %{
    github: github
  } do
    assert mirror_url() == "https://github.com/" <> repo <> ".git"
    assert branches(github) == ["master"]
  end

  # Scenario: The history scan fails

  defgiven ~r/^a new commit on master whose history scan finds a secret\z/, _, %{tmp_dir: tmp} do
    {:ok, tmp |> repos!() |> Map.merge(%{pushed: "master", scan: "failure"})}
  end

  # The push of the Given starts its run. After the push of a branch, the next merge publishes master from a checkout
  # that holds the branch too.
  defwhen ~r/^CI runs\z/, _, %{github: github, pushed: pushed, scan: scan} = state do
    before = {git!(github, ["rev-parse", "master"]), branches(github)}
    run = ci_runs(state, pushed, scan)
    next = if pushed == "master", do: run, else: ci_runs(state, "master", "success")
    {:ok, %{before: before, run: run, next: next}}
  end

  defthen ~r/^CI pushes nothing to GitHub\z/, _, %{run: run, github: github, before: before} do
    assert run == :skipped
    assert {git!(github, ["rev-parse", "master"]), branches(github)} == before
  end

  # Scenario: An Engineer pushes a branch

  defgiven ~r/^an Engineer pushes a branch of a Card\z/, _, %{tmp_dir: tmp} do
    repos = repos!(tmp)
    git!(repos.work, ["checkout", "--quiet", "-b", "engineer/398-a-card"])
    File.write!(Path.join(repos.work, "wip.py"), "print(3)\n")
    commit!(repos.work, "work in progress")
    git!(repos.work, ["push", "--quiet", "origin", "engineer/398-a-card"])
    {:ok, Map.merge(repos, %{pushed: "engineer/398-a-card", scan: "success"})}
  end

  defthen ~r/^GitHub does not get that branch\z/, _, %{run: run, next: next, github: github} do
    assert run == :skipped
    assert next.code == 0, next.output
    assert branches(github) == ["master"]
  end

  # Scenario: GitHub refuses the push

  defgiven ~r/^a master on GitHub that the new master does not contain\z/, _, %{tmp_dir: tmp} do
    repos = repos!(tmp)
    stray = Path.join(tmp, "stray")
    git!(tmp, ["clone", "--quiet", repos.github, stray])
    File.write!(Path.join(stray, "stray.py"), "print(4)\n")
    commit!(stray, "a commit made on GitHub")
    git!(stray, ["push", "--quiet", "origin", "master"])
    {:ok, repos}
  end

  defwhen ~r/^CI publishes master\z/, _, %{github: github} = state do
    before = {git!(github, ["rev-parse", "master"]), branches(github)}
    {:ok, %{before: before, run: ci_runs(state, "master", "success")}}
  end

  defthen ~r/^the job fails and names the refused push\z/, _, %{run: run} do
    assert run.code != 0
    assert run.output =~ "GitHub refused the push of master"
  end

  defthen ~r/^CI deletes no branch of GitHub\z/, _, %{github: github, before: before} do
    assert {git!(github, ["rev-parse", "master"]), branches(github)} == before
  end

  # A Gitea repo whose master is one commit ahead of the master of GitHub, and a GitHub repo that also holds the
  # branches that the old push mirror copied.
  defp repos!(tmp) do
    work = Path.join(tmp, "work")
    gitea = Path.join(tmp, "gitea.git")
    github = Path.join(tmp, "FrancoB411-conductor.git")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])
    File.write!(Path.join(work, "README.md"), "# A repo\n")
    # The checkout of CI holds the script of this repo, so the stand-in repo holds it too.
    File.mkdir_p!(Path.join(work, "scripts"))
    File.cp!(@script, Path.join(work, @script))
    commit!(work, "first")
    git!(tmp, ["init", "--quiet", "--bare", "--initial-branch=master", gitea])
    git!(tmp, ["init", "--quiet", "--bare", "--initial-branch=master", github])
    git!(work, ["remote", "add", "origin", gitea])
    git!(work, ["push", "--quiet", "origin", "master"])

    git!(work, [
      "push",
      "--quiet",
      github,
      "master",
      "master:engineer/1-old-work",
      "master:feature-x"
    ])

    File.write!(Path.join(work, "app.py"), "print(1)\n")
    commit!(work, "a merge")
    git!(work, ["push", "--quiet", "origin", "master"])
    %{work: work, gitea: gitea, github: github}
  end

  # One push to `branch` of Gitea, with the history scan ending in `scan`. When Gitea Actions runs the job
  # publish-github, it clones Gitea as the checkout does (fetch-depth: 0) and runs its push step.
  defp ci_runs(%{tmp_dir: tmp, gitea: gitea, github: github}, branch, scan) do
    workflow = YamlElixir.read_from_file!(@workflow)

    if runs?(workflow, branch, scan) do
      ci = Path.join(tmp, "ci-" <> String.replace(branch, "/", "-"))
      File.rm_rf!(ci)
      git!(tmp, ["clone", "--quiet", "--branch", branch, gitea, ci])
      # The install of git is not run: the machine of the test has git.
      [step] =
        workflow
        |> get_in(["jobs", @job, "steps"])
        |> Enum.filter(&(&1["name"] == "Push master to GitHub"))

      env = [{"GH_MIRROR_URL", github}, {"GH_MIRROR_TOKEN", "a-stand-in-key"} | env()]

      {out, code} =
        System.cmd("bash", ["-e", "-c", step["run"]], cd: ci, env: env, stderr_to_stdout: true)

      %{code: code, output: out}
    else
      :skipped
    end
  end

  # The rules of Gitea Actions for this job: the workflow starts on a push to one of the branches of `on.push`, and the
  # job runs only when each job it needs passed and its `if` holds for a push to that branch.
  defp runs?(workflow, branch, scan) do
    job = get_in(workflow, ["jobs", @job])
    triggers = Map.get(workflow, "on", Map.get(workflow, true))
    event = %{"gitea.event_name" => "push", "gitea.ref" => "refs/heads/" <> branch}

    assert "history-scan" in List.wrap(job["needs"])

    branch in get_in(triggers, ["push", "branches"]) and scan == "success" and
      holds?(job["if"], event)
  end

  # Evaluates an `if` of the form `a == 'x' && b != 'y'`, the only form this job uses. Any other form fails the test, so
  # a change to the `if` that this reader cannot evaluate never passes unread.
  defp holds?(condition, event) do
    condition
    |> String.split("&&")
    |> Enum.all?(fn clause ->
      case Regex.run(~r/^\s*([\w.]+)\s*(==|!=)\s*'([^']*)'\s*\z/, clause) do
        [_, key, "==", value] -> Map.fetch!(event, key) == value
        [_, key, "!=", value] -> Map.fetch!(event, key) != value
        nil -> flunk("the `if` of #{@job} has a clause this test cannot evaluate: #{clause}")
      end
    end)
  end

  # The GitHub repo that the job pushes to. The scenarios run the push step against a local stand-in for it.
  defp mirror_url do
    @workflow |> YamlElixir.read_from_file!() |> get_in(["jobs", @job, "env", "GH_MIRROR_URL"])
  end

  defp branches(repo) do
    repo
    |> git!(["for-each-ref", "--format=%(refname:short)", "refs/heads"])
    |> String.split("\n", trim: true)
  end
end
