defmodule Conductor.Adapters.GitHost.Gitea.WorkflowsTest do
  # dendral/conductor#122: the checks that a repo's CI files require of a pull request, named as Gitea names each
  # job's commit status.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea.Workflows

  test "each job of a file that runs on pull_request, by the workflow's name and the job's name or key" do
    text = """
    name: PR QA
    on:
      pull_request:
        branches: [master]
    jobs:
      test:
        runs-on: ubuntu-latest
      lint:
        name: Lint the workflows
        runs-on: ubuntu-latest
    """

    assert Workflows.required(".gitea/workflows/pr-qa.yml", text) ==
             ["PR QA / Lint the workflows (pull_request)", "PR QA / test (pull_request)"]
  end

  test "the events as a word or a list count, and a file with no name takes its path" do
    assert Workflows.required(
             ".gitea/workflows/a.yml",
             "on: pull_request\njobs:\n  scan: {runs-on: x}\n"
           ) ==
             [".gitea/workflows/a.yml / scan (pull_request)"]

    assert Workflows.required(
             "b.yml",
             "name: B\non: [push, pull_request]\njobs:\n  scan: {runs-on: x}\n"
           ) ==
             ["B / scan (pull_request)"]
  end

  test "a file that runs on no pull request, a job with a matrix, and a text that is no workflow give none" do
    assert Workflows.required("c.yml", "name: C\non: push\njobs:\n  build: {runs-on: x}\n") == []

    matrix =
      "name: D\non: pull_request\njobs:\n  test:\n    strategy:\n      matrix:\n        os: [a, b]\n"

    assert Workflows.required("d.yml", matrix) == []

    assert Workflows.required("e.yml", "jobs: [") == []
    assert Workflows.required("f.yml", "name: F\n") == []
  end

  test "the CI files of this repo name the checks that Gitea wrote on master's newest pull request commit" do
    names =
      for path <- Path.wildcard(".gitea/workflows/*.yml"),
          name <- Workflows.required(path, File.read!(path)),
          do: name

    assert "PR QA / test (pull_request)" in names

    # dendral/conductor#339: no CI check fails a branch behind master; the Check MasterCurrent updates the branch.
    refute "PR current / pr-current (pull_request)" in names
  end
end
