defmodule Conductor.Features.Conductor376Test do
  # dendral/conductor#376: the job history-scan of Publish to GitHub reads every commit of the repo, so the repo is safe
  # to mirror to GitHub. The scenario builds an origin repo in a temporary folder, clones it as the checkout of CI does,
  # and runs the real steps of the job: each `run:` step but the install of gitleaks. It needs gitleaks on the PATH:
  # tagged gitleaks, so `mix test` leaves it out, and the step "The full Secret Scan finds a secret in an old commit" of
  # PR QA installs gitleaks with the pin of the workflow and runs `mix test --only gitleaks`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-376.feature"

  import Conductor.TestGit

  @moduletag :tmp_dir
  @moduletag :gitleaks

  @workflow ".gitea/workflows/publish-github.yml"

  # Scenario: CI scans every commit

  # Two origin repos with the same clean master. In the repo leaky, one secret sits in an old commit of a branch whose
  # tip removed it again, and one sits only in the head of a pull request. The key is built at run time, so no file of
  # this repo holds it.
  defgiven ~r/^the repo with its whole history\z/, _, %{tmp_dir: tmp} do
    clean = origin!(tmp, "clean")
    leaky = origin!(tmp, "leaky")
    work = Path.join(tmp, "leaky-work")
    git!(tmp, ["clone", "--quiet", leaky, work])

    branch_key = aws_key()
    git!(work, ["checkout", "--quiet", "-b", "old-work"])
    File.write!(Path.join(work, "deploy.env"), "aws_access_key_id = #{branch_key}\n")
    branch_commit = commit!(work, "add the deploy settings")
    File.write!(Path.join(work, "deploy.env"), "aws_access_key_id = from-the-vault\n")
    commit!(work, "read the key from the vault")
    git!(work, ["push", "--quiet", "origin", "old-work"])

    pull_key = aws_key()
    git!(work, ["checkout", "--quiet", "master"])
    File.write!(Path.join(work, "ci.env"), "aws_access_key_id = #{pull_key}\n")
    pull_commit = commit!(work, "a pull request closed without merge")
    git!(work, ["push", "--quiet", "origin", "HEAD:refs/pull/7/head"])

    {:ok,
     %{
       clean: clean,
       leaky: leaky,
       keys: [branch_key, pull_key],
       secret_commits: [branch_commit, pull_commit]
     }}
  end

  defwhen ~r/^CI runs the full Secret Scan\z/, _, %{tmp_dir: tmp, clean: clean, leaky: leaky} do
    {:ok,
     %{clean_run: run_job(tmp, clean, "clean-ci"), leaky_run: run_job(tmp, leaky, "leaky-ci")}}
  end

  defthen ~r/^gitleaks reads every commit of every branch\z/, _, %{leaky_run: run} do
    # The clone of CI holds every commit of origin: the branches and the head of each pull request.
    all = String.to_integer(git!(run.ci, ["rev-list", "--all", "--count"]))
    assert all == 5
    assert run.output =~ ~r/\b#{all} commits scanned/, run.output
  end

  defthen ~r/^the scan passes only when no commit holds a secret\z/,
          _,
          %{clean_run: clean, leaky_run: leaky, keys: keys, secret_commits: commits} do
    assert clean.code == 0, clean.output
    assert clean.output =~ "no leaks found"

    assert leaky.code != 0, leaky.output
    for commit <- commits, do: assert(leaky.output =~ "Commit:      #{commit}", leaky.output)

    # The log of CI is public to each reader of the repo: the scan names the commit and file, never the secret.
    for key <- keys, do: refute(leaky.output =~ key)
    assert leaky.output =~ "REDACTED"
  end

  # Clones `origin` as the checkout of CI does (fetch-depth: 0), and runs the `run:` steps of the job history-scan in
  # order, but the install of gitleaks. The output of the last step is the output of the scan.
  defp run_job(tmp, origin, name) do
    ci = Path.join(tmp, name)
    git!(tmp, ["clone", "--quiet", origin, ci])

    steps =
      @workflow
      |> YamlElixir.read_from_file!()
      |> get_in(["jobs", "history-scan", "steps"])
      |> Enum.filter(&(&1["run"] && &1["name"] != "Install gitleaks"))

    assert length(steps) == 2

    Enum.reduce(steps, nil, fn step, _ ->
      {out, code} =
        System.cmd("bash", ["-e", "-c", step["run"]],
          cd: ci,
          env: env(),
          stderr_to_stdout: true
        )

      %{ci: ci, code: code, output: String.replace(out, ~r/\e\[[0-9;]*m/, "")}
    end)
  end

  defp origin!(tmp, name) do
    work = Path.join(tmp, name <> "-init")
    origin = Path.join(tmp, name <> ".git")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])
    File.write!(Path.join(work, "README.md"), "# A repo\n")
    commit!(work, "first")
    File.write!(Path.join(work, "app.py"), "print(1)\n")
    commit!(work, "second")
    git!(tmp, ["clone", "--quiet", "--bare", work, origin])
    origin
  end

  # An AWS access key of the form that gitleaks finds: AKIA and 16 random letters or digits of base 32.
  # Sixteen distinct characters, so the key's entropy is at least 3.88 bits. gitleaks drops an `aws-access-token`
  # whose entropy is below 3, and a draw with repeats fell below it about once in 4,000 keys, so CI missed one
  # (conductor#541).
  defp aws_key do
    alphabet = ~c"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
    "AKIA" <> List.to_string(Enum.take_random(alphabet, 16))
  end
end
