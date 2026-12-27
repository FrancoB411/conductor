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

    # The jobs that check something, each by its own name (conductor#775).
    assert names == [
             "Code Scan / code-scan (pull_request)",
             "Code Scan / image (pull_request)",
             "PR QA / checks (pull_request)",
             "PR QA / e2e-1 (pull_request)",
             "PR QA / e2e-2 (pull_request)",
             "PR QA / image (pull_request)",
             "PR QA / law-mutants (pull_request)",
             "PR QA / laws (pull_request)",
             "PR QA / lint-workflows (pull_request)",
             "PR QA / suite (pull_request)",
             "Secret Scan / secret-scan (pull_request)"
           ]
  end

  # conductor#777: the jobs that test a commit of master.
  test "a file tests master in each form of `on` that names a pull request and a push" do
    names = fn on -> Workflows.on_master("w.yml", "name: W\non: #{on}\njobs:\n  a: {}\n") end

    assert names.("[pull_request, push]") == ["W / a (push)"]
    assert names.("{pull_request: {}, push: {}}") == ["W / a (push)"]
    assert names.("{pull_request: {}, push: {branches: master}}") == ["W / a (push)"]
    assert names.("[pull_request]") == []
    assert names.("pull_request") == []
    assert names.("push") == []
    assert Workflows.on_master("w.yml", "no: workflow") == []
  end
end
