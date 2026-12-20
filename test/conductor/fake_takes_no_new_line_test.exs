defmodule Conductor.FakeTakesNoNewLineTest do
  # conductor#607: the old test GitHost takes no new rule (docs/decisions/20261219211001-one-gitea-stand-in.md). CI and
  # `mix precommit` run one shell line, each with its own base; test/features/conductor_607_test.exs runs it on a branch.
  # These tests keep the two copies of the shell line equal, and keep the moved tests of test/conductor/adapters/ on the
  # Gitea twin.
  use ExUnit.Case, async: true

  @fake "test/support/adapters/git_host/fake.ex"

  test "the CI step runs the shell line of the precommit line, with the base of the step Code changed?" do
    line = Enum.find(Mix.Project.config()[:aliases][:precommit], &(&1 =~ @fake))
    assert ["cmd", "sh", "-c", script, name, "origin/master"] = OptionParser.split(line)

    workflow = File.read!(".gitea/workflows/pr-qa.yml")
    assert workflow =~ "name: The old test GitHost takes no new rule"
    # <<36>> is the dollar sign: Gitea's fill changes every dollar sign in test/**.
    assert workflow =~ "sh -c '#{script}' #{name} \"#{<<36>>}{{ steps.changes.outputs.base }}\""
  end

  test "no test of test/conductor/adapters/ names the old test GitHost, except the contract test" do
    callers =
      for path <- Path.wildcard("test/conductor/adapters/**/*.exs"),
          File.read!(path) =~ "GitHost.Fake",
          do: path

    assert callers == ["test/conductor/adapters/git_host/merged_pull_contract_test.exs"]
  end
end
