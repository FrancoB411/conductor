defmodule Conductor.Features.Conductor415Test do
  # dendral/conductor#415: `mix precommit` holds the changed-line gate of CI. The scenarios build a repo in a temporary
  # folder: master holds lib/a.ex, and a branch adds lines to it. They run the real gate line of the precommit alias,
  # as `mix cmd` runs it, and the real gate line of the CI step "Changed lines are covered", on a cobertura report of
  # lib/a.ex; test/conductor/changed_lines_gate_test.exs proves that the alias writes that report before the gate.
  # It needs a diff-cover with --format on the PATH: tagged diff_cover, so `mix test` leaves it out, and the CI step
  # "Changed lines are covered" installs diff-cover and runs `mix test --only diff_cover`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-415.feature"

  import Conductor.TestGit

  alias Conductor.PrQa

  @moduletag :tmp_dir
  @moduletag :diff_cover

  @file_path "lib/a.ex"

  # Master holds lines 1 to 3 of lib/a.ex; the branch adds lines 4 and 5. Each line of the report has a hit, except the
  # lines of `uncovered`.
  defp branch!(tmp, uncovered) do
    work = Path.join(tmp, "work")
    origin = Path.join(tmp, "origin.git")
    clone = Path.join(tmp, "clone")
    git!(tmp, ["init", "--quiet", "--initial-branch=master", work])
    File.mkdir_p!(Path.join(work, "lib"))
    File.write!(Path.join(work, @file_path), "defmodule A do\n  def a, do: 1\nend\n")
    commit!(work, "master")
    git!(tmp, ["clone", "--quiet", "--bare", work, origin])
    # The Engineer clones the repo, so origin/master is there, and commits on a branch.
    git!(tmp, ["clone", "--quiet", origin, clone])
    git!(clone, ["checkout", "--quiet", "-b", "engineer/1-change"])

    File.write!(
      Path.join(clone, @file_path),
      "defmodule A do\n  def a, do: 1\nend\n\ndefmodule B, do: def(b, do: 2)\n"
    )

    commit!(clone, "branch")
    hits = for n <- 1..5, into: %{}, do: {n, if(n in uncovered, do: 0, else: 1)}
    %{clone: clone, hits: hits}
  end

  defp precommit!(%{clone: clone, hits: hits}),
    do: PrQa.run_gate(clone, PrQa.precommit_gate(), @file_path, hits)

  # Scenario: A changed line with no test fails precommit

  defgiven ~r/^a branch that adds a line of lib\/ that no test runs\z/, _, %{tmp_dir: tmp} do
    {:ok, branch!(tmp, [5])}
  end

  defwhen ~r/^the Engineer runs mix precommit\z/, _, state do
    {out, code} = precommit!(state)
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^precommit fails, and its output names the file and the line\z/, _, %{
    out: out,
    code: code
  } do
    assert code != 0, out
    assert out =~ ~r/#{@file_path} \(\d+(\.\d+)?%\): Missing lines 5\b/, out
  end

  # Scenario: A covered change passes

  defgiven ~r/^a branch whose changed lines of lib\/ each run in a test\z/, _, %{tmp_dir: tmp} do
    {:ok, branch!(tmp, [])}
  end

  defthen ~r/^the changed-line step passes\z/, _, %{out: out, code: code} do
    assert code == 0, out
    assert out =~ "#{@file_path} (100%)"
  end

  # Scenario: CI and precommit agree

  defgiven ~r/^the same commit\z/, _, %{tmp_dir: tmp} do
    {:ok, branch!(tmp, [])}
  end

  # CI's step "Code changed?" reads master, and the step "Changed lines are covered" gives that commit as the base.
  defwhen ~r/^CI and mix precommit run the changed-line step\z/, _, %{clone: clone, tmp_dir: tmp} do
    base = PrQa.code_changed!(clone, tmp)["base"]
    {:ok, %{ci: PrQa.ci_gate(base), precommit: PrQa.precommit_gate(), base: base}}
  end

  defthen ~r/^both run the same diff-cover command with --fail-under=100, and both give the same result\z/,
          _,
          %{ci: ci, precommit: precommit, base: base} = state do
    # The two lines differ only in their base, and the one script holds the diff-cover flags.
    assert String.replace(ci, ~s("#{base}"), "<base>") ==
             String.replace(precommit, "origin/master", "<base>")

    script = File.read!("scripts/changed-lines-covered.exs")
    assert script =~ ~s("--fail-under=100")

    for uncovered <- [[], [4]] do
      hits = for n <- 1..5, into: %{}, do: {n, if(n in uncovered, do: 0, else: 1)}
      {ci_out, ci_code} = PrQa.run_gate(state.clone, ci, @file_path, hits)
      {pre_out, pre_code} = PrQa.run_gate(state.clone, precommit, @file_path, hits)
      assert ci_code == pre_code, ci_out <> pre_out
      assert String.replace(ci_out, base, "origin/master") == pre_out
    end
  end
end
