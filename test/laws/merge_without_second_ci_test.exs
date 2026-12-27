defmodule Conductor.Laws.MergeWithoutSecondCITest do
  @moduledoc """
  The laws of a merge with no second CI run (conductor#777; guides/architecture/card-lifecycle.md, "Which Card merges
  next"), as properties over any two lists of files and any CI result of master:

  - `MergeSharesNoCodeFile`: a merge without a second CI run shares no code file with the new part of master. The walk of
    a green, reviewed branch behind master reaches the merge exactly when no code file is in both lists, both lists are
    known, and the CI of the newest commit of master is green or runs.
  - `RedMasterNeedsSecondCI`: a red master allows no merge without a second CI run, whatever the files are. Then the walk
    stops at `MasterCurrent`, whose fix is the update of the branch, and CI runs on the new commit.

  Lynx does not translate them: `Conductor.Core.SecondCI` reads a path with a regular expression.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.ValidSpec
  alias Conductor.Core.SecondCI
  alias Conductor.LawCases

  # Code files, some of which reach everything, and text. The lists are short, so many pairs share a file.
  @code [
    "lib/a.ex",
    "mix.exs",
    "config/config.exs",
    "test/support/x.ex",
    "docs.ex",
    "lib/guides/b.ex"
  ]
  @text ["README.md", "guides/start.md", "guides/picture.svg", "docs/decisions/1.md", "LICENSE"]

  #   Law: MergeSharesNoCodeFile
  #     Given any files of a green, reviewed branch, any files that master gained, and any CI result of master
  #     When the walk runs
  #     Then it reaches the merge exactly when the two lists share no code file, both are known, and master is not red
  property "MergeSharesNoCodeFile: a merge without a second CI run shares no code file with the new part of master" do
    check all(read <- read(), max_runs: LawCases.max_runs(2_000)) do
      merges? = merges?(read)

      if merges? do
        assert is_list(read.changed) and is_list(read.gained)
        assert shared_code(read) == []
        assert read.master_ci in ["success", "pending"]
      else
        assert read.changed == :unknown or read.gained == :unknown or shared_code(read) != [] or
                 read.master_ci not in ["success", "pending"]
      end

      # Which list is the branch's and which is master's changes nothing.
      swapped = %{read | changed: read.gained, gained: read.changed}
      assert SecondCI.needed?(swapped) == SecondCI.needed?(read)
    end
  end

  #   Law: RedMasterNeedsSecondCI
  #     Given any files, and a newest commit of master whose CI failed, was cancelled or never started
  #     When the walk runs
  #     Then it stops at MasterCurrent, whose fix updates the branch
  property "RedMasterNeedsSecondCI: a red master allows no merge without a second CI run" do
    check all(
            read <- read(),
            ci <- member_of(["failure", "error", nil]),
            max_runs: LawCases.max_runs(500)
          ) do
      refute merges?(%{read | master_ci: ci})
    end
  end

  # True when the walk of a green, reviewed Card behind master reaches the merge.
  defp merges?(read) do
    pull_request =
      PullRequest.with_second_ci(
        %PullRequest{
          card: "c#1",
          number: 1,
          head: "abc",
          ci: "success",
          ci_commit: "abc",
          behind: "m2"
        },
        read
      )

    facts = %{
      column: "Build",
      approved: %Card{card: "c#1"},
      card: %Card{card: "c#1", labels: []},
      code_review: %CodeReview{
        card: "c#1",
        commit: "abc",
        round: 1,
        verdict: "pass",
        blocking: []
      },
      pull_request: pull_request
    }

    case ValidSpec.walk("c#1", facts, %{}) do
      {%{stage: :review, fix: :merge_pull_request}, _results} ->
        true

      {%{stage: :build, check: MasterCurrent, fix: :update_branch}, _results} ->
        false
    end
  end

  defp shared_code(%{changed: changed, gained: gained}),
    do: for(file <- changed, file in gained, file in @code, do: file)

  defp read,
    do:
      fixed_map(%{
        changed: files(),
        gained: files(),
        master_ci:
          member_of(["success", "pending", "success", "pending", "failure", "error", nil])
      })

  defp files,
    do:
      frequency([
        {8, list_of(member_of(@code ++ @text), max_length: 3)},
        {1, constant(:unknown)}
      ])
end
