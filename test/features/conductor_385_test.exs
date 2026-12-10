defmodule Conductor.Features.Conductor385Test do
  # dendral/conductor#385: the coverage step of PR QA passes on a pull request whose branch is behind master. The
  # scenario builds a repo in a temporary folder, with master one commit past the branch of the pull request, and runs
  # the real steps of PR QA that touch git: the step "Code changed?", a Playwright run of the end-to-end step
  # with the real test/visual/playwright.config.mjs, as on the runner of CI (GITHUB_ACTIONS and the event of a pull
  # request), and then the gate line of the step "Changed lines are covered", which runs
  # scripts/changed-lines-covered.exs (conductor#415). Playwright in CI reads git in the
  # folder of its config; a shallow fetch of master there cut the history, and diff-cover found no merge base.
  # It needs diff-cover on the PATH and the node modules of test/visual (`npm ci` in test/visual): tagged diff_cover,
  # so `mix test` leaves it out, and the CI step "Changed lines are covered" of the job suite runs it after the step
  # "The node modules of test/visual".
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-385.feature"

  import Conductor.TestGit

  alias Conductor.PrQa

  @moduletag :tmp_dir
  @moduletag :diff_cover

  @visual Path.expand("../visual", __DIR__)

  # Scenario: A pull request whose branch is behind master

  # Master holds the Playwright config of the repo and one spec that needs no browser. The pull request branches from
  # the first master commit and adds change.py; then master gets a second commit.
  defgiven ~r/^a pull request whose branch does not hold the newest master commit\z/, _, %{
    tmp_dir: tmp
  } do
    modules = Path.join(@visual, "node_modules")
    assert File.dir?(modules), "#{modules} is missing: run `npm ci` in test/visual"

    work = Path.join(tmp, "work")
    origin = Path.join(tmp, "origin.git")
    ci = Path.join(tmp, "ci")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])
    File.write!(Path.join(work, "base.py"), "print(1)\n")
    File.mkdir_p!(Path.join(work, "test/visual"))

    # The config and its reporter (conductor#406).
    for file <- ["playwright.config.mjs", "reporter.mjs"],
        do: File.cp!(Path.join(@visual, file), Path.join(work, "test/visual/#{file}"))

    # A file name that one project of the config matches.
    File.write!(Path.join(work, "test/visual/favicon.spec.mjs"), """
    import { test } from "@playwright/test"
    test("needs no browser", () => {})
    """)

    fork = commit!(work, "master")
    git!(tmp, ["clone", "--quiet", "--bare", work, origin])
    git!(work, ["remote", "add", "origin", origin])
    git!(work, ["checkout", "--quiet", "-b", "pr"])
    File.write!(Path.join(work, "change.py"), "a = 1\nb = 2\n")
    commit!(work, "pr")
    git!(work, ["push", "--quiet", "origin", "pr"])
    git!(work, ["checkout", "--quiet", "master"])
    File.write!(Path.join(work, "base.py"), "print(2)\n")
    commit!(work, "master moves on")
    git!(work, ["push", "--quiet", "origin", "master"])

    # CI checks out the pull request with its full history (fetch-depth: 0), and npm ci gives test/visual its modules.
    git!(tmp, ["clone", "--quiet", origin, ci])
    git!(ci, ["checkout", "--quiet", "pr"])
    File.ln_s!(modules, Path.join(ci, "test/visual/node_modules"))
    {:ok, %{ci: ci, fork: fork}}
  end

  defwhen ~r/^CI runs the test job\z/, _, %{ci: ci, tmp_dir: tmp} do
    outputs = PrQa.code_changed!(ci, tmp)
    assert outputs["code"] == "true"
    base = outputs["base"]

    # The event of a pull request, as the runner gives it: its base is the newest master commit.
    event = Path.join(tmp, "event.json")

    File.write!(
      event,
      ~s({"pull_request": {"title": "pr", "number": 1, "base": {"sha": "#{base}"}}})
    )

    {out, code} =
      System.cmd("npx", ["playwright", "test"],
        cd: Path.join(ci, "test/visual"),
        env: [{"GITHUB_ACTIONS", "true"}, {"GITHUB_EVENT_PATH", event}],
        stderr_to_stdout: true
      )

    assert code == 0, out
    {:ok, %{base: base}}
  end

  defthen ~r/^the coverage step compares with the merge base of master and the branch\z/,
          _,
          %{ci: ci, base: base, fork: fork} do
    assert git!(ci, ["merge-base", base, "HEAD"]) == fork
    refute File.exists?(Path.join(ci, ".git/shallow"))
    {:ok, %{}}
  end

  defthen ~r/^it reports the coverage of the changed lines, not "no merge base"\z/,
          _,
          %{ci: ci, base: base} do
    # The gate line of CI gives the gate the base that "Code changed?" read, and no other.
    assert PrQa.ci_gate(base) ==
             ~s(elixir scripts/changed-lines-covered.exs --compare-branch="#{base}")

    {out, code} = PrQa.diff_cover(ci, base, 1)
    refute out =~ "no merge base"
    assert code == 0, out
    assert out =~ "Diff: #{base}...HEAD"
    assert out =~ "change.py (100%)"
  end
end
