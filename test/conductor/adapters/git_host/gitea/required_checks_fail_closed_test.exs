defmodule Conductor.Adapters.GitHost.Gitea.RequiredChecksFailClosedTest do
  @moduledoc """
  The check of a Rule of guides/architecture/card-lifecycle.md, section 3 (dendral/conductor#449):
  RequiredChecksReported fails closed, so a pull request whose changed files Conductor cannot read keeps every job
  required. A job whose path filter Conductor cannot read stays required too. And a failed read of the changed files
  sends no `RequiredChecks` Fact, so no Fact leaves out a job on files that Conductor did not read.
  """

  # Not async: the last test names the Gitea module as the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route
  alias Conductor.Adapters.GitHost.Gitea.Workflows
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.GitHost.PullRequestReader
  alias Plug.Conn
  alias Req.Test

  @path ".gitea/workflows/visual-landing.yml"
  @job "Visual landing / visual-landing (pull_request)"

  defp workflow(paths),
    do:
      "name: Visual landing\non:\n  pull_request:\n    #{paths}\n" <>
        "jobs:\n  visual-landing:\n    runs-on: ubuntu-latest\n"

  test "unknown changed files keep a job with a paths or paths-ignore filter" do
    assert Workflows.required(@path, workflow("paths: ['test/visual/**']"), :unknown) == [@job]
    assert Workflows.required(@path, workflow("paths-ignore: ['**']"), :unknown) == [@job]
  end

  test "a filter that is no list of patterns, or a pattern that is no valid expression, keeps the job" do
    for filter <- ["paths: 'test/visual/**'", "paths: []", "paths: [7]", "paths: ['[z-a]']"] do
      assert Workflows.required(@path, workflow(filter), ["Makefile"]) == [@job], filter
    end
  end

  test "the Gitea Adapter keeps the job when the changed files are unknown" do
    Test.stub(Gitea, fn conn ->
      {status, body} =
        if String.ends_with?(conn.request_path, "/contents/.gitea/workflows"),
          do: {200, [%{"type" => "file", "name" => "visual-landing.yml", "path" => @path}]},
          else: {200, %{"content" => Base.encode64(workflow("paths: ['test/visual/**']"))}}

      conn |> Conn.put_status(status) |> Test.json(body)
    end)

    assert Route.cassette(fn -> Gitea.required_checks("dendral-platform", "master", :unknown) end) ==
             {:ok, [@job]}
  end

  # The Gitea Adapter reads the pull request through the Gitea twin (conductor#607).
  test "a failed read of the changed files sends no RequiredChecks Fact" do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    card = Twin.add_card()
    :ok = Twin.open_pull_request(card, "c0ffee1")
    Twin.fail(card, :pull_files, 500)

    assert_raise MatchError, fn -> PullRequestReader.read(card, "", nil) end
  end
end
