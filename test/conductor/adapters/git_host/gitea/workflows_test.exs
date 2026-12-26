defmodule Conductor.Adapters.GitHost.Gitea.WorkflowsTest do
  # dendral/conductor#122: the checks that a repo's CI files require of a pull request, named as Gitea names each
  # job's commit status.
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea.Workflows

  doctest Workflows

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

    assert Workflows.required(".gitea/workflows/pr-qa.yml", text, :unknown) ==
             ["PR QA / Lint the workflows (pull_request)", "PR QA / test (pull_request)"]
  end

  test "the events as a word or a list count, and a file with no name takes its path" do
    assert Workflows.required(
             ".gitea/workflows/a.yml",
             "on: pull_request\njobs:\n  scan: {runs-on: x}\n",
             :unknown
           ) ==
             [".gitea/workflows/a.yml / scan (pull_request)"]

    assert Workflows.required(
             "b.yml",
             "name: B\non: [push, pull_request]\njobs:\n  scan: {runs-on: x}\n",
             :unknown
           ) ==
             ["B / scan (pull_request)"]
  end

  test "a file that runs on no pull request, a job with a matrix, and a text that is no workflow give none" do
    assert Workflows.required(
             "c.yml",
             "name: C\non: push\njobs:\n  build: {runs-on: x}\n",
             :unknown
           ) == []

    matrix =
      "name: D\non: pull_request\njobs:\n  test:\n    strategy:\n      matrix:\n        os: [a, b]\n"

    assert Workflows.required("d.yml", matrix, :unknown) == []

    assert Workflows.required("e.yml", "jobs: [", :unknown) == []
    assert Workflows.required("f.yml", "name: F\n", :unknown) == []
  end

  test "the CI files of this repo name the checks that Gitea wrote on master's newest pull request commit" do
    names =
      for path <- Path.wildcard(".gitea/workflows/*.yml"),
          name <- Workflows.required(path, File.read!(path), :unknown),
          do: name

    assert "PR QA / test (pull_request)" in names

    # dendral/conductor#339: the job stays as a no-op, because master's CI files name the required checks.
    assert "PR current / pr-current (pull_request)" in names
  end
end
