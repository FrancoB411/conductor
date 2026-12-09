defmodule Conductor.Architecture.PullRequestChecksReportTest do
  @moduledoc """
  Each required check reports (conductor#402). Conductor makes each job of a CI file that runs on `pull_request` a
  required check. A job that needs a job which every pull request skips never starts and gets no status, so each pull
  request stops at RequiredChecksReported. No job of such a file needs one
  (`Conductor.Adapters.GitHost.Gitea.CiReports`).
  """
  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea.CiReports

  test "no job of a pull request workflow needs a job that every pull request skips" do
    workflows = Path.wildcard(".gitea/workflows/*.{yml,yaml}")
    assert workflows != []

    for path <- workflows do
      assert CiReports.unreported(File.read!(path)) == [],
             "#{path}: a job needs a job that every pull request skips, so its required check never reports. " <>
               "Move the job to a workflow that runs on no pull_request."
    end
  end

  test "the check finds a job that needs a skipped job, also through another job" do
    workflow = """
    on:
      pull_request:
      push:
        branches: [master]
    jobs:
      scan:
        if: gitea.event_name != 'pull_request'
      publish:
        needs: scan
        if: gitea.event_name == 'push'
      notify:
        needs: [publish]
      test: {}
      lint:
        needs: [test]
    """

    assert CiReports.unreported(workflow) == ["notify", "publish"]
    # The same jobs in a workflow that runs on no pull request give no required check.
    assert CiReports.unreported(String.replace(workflow, "  pull_request:\n", "")) == []
  end

  test "the check reads which `if` every pull request skips" do
    assert CiReports.skipped_on_pull_request?("gitea.event_name == 'push'")
    assert CiReports.skipped_on_pull_request?("github.event_name != 'pull_request' && x == 'y'")
    refute CiReports.skipped_on_pull_request?("gitea.event_name == 'pull_request'")
    refute CiReports.skipped_on_pull_request?("gitea.event_name == 'push' || always()")
    refute CiReports.skipped_on_pull_request?(nil)
  end
end
