defmodule Conductor.Features.Conductor449Test do
  # dendral/conductor#449: a job whose workflow has a paths filter is a required check of a pull request only when the
  # pull request changes a file that the filter matches. The scenarios stub Gitea with master's workflow
  # "Visual landing" of Dendral-Platform, as the Card quotes it, and with the files that each pull request changes. The
  # GitHost Adapter reads both, as the GitHost Sensor reads them for the Card's RequiredChecks Fact.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-449.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin.Route
  alias Plug.Conn
  alias Req.Test

  @repo "dendral-platform"
  @path ".gitea/workflows/visual-landing.yml"

  @workflow """
  name: Visual landing
  on:
    pull_request:
      paths:
        - "test/visual/**"
        - "scripts/visual-landing.sh"
        - ".gitea/workflows/visual-landing.yml"
  jobs:
    visual-landing:
      runs-on: ubuntu-latest
  """

  # A workflow with no filter: each pull request runs it.
  @qa_path ".gitea/workflows/pr-qa.yml"
  @qa "name: PR QA\non: pull_request\njobs:\n  test:\n    runs-on: ubuntu-latest\n"

  # Scenario: The pull request does not touch the paths

  defgiven ~r/^master's workflow "Visual landing" runs on pull_request with paths "test\/visual\/\*\*"\z/,
           _,
           _state do
    {:ok, %{}}
  end

  defgiven ~r/^pull request 762 changes only scripts\/tunnels.sh and the Makefile\z/, _, _state do
    {:ok, %{files: ["scripts/tunnels.sh", "Makefile"]}}
  end

  # Scenario: The pull request touches the paths

  defgiven ~r/^pull request 763 changes test\/visual\/landing.spec.mjs\z/, _, _state do
    {:ok, %{files: ["test/visual/landing.spec.mjs"]}}
  end

  defwhen ~r/^Conductor lists the required checks of pull request (?<number>\d+)\z/,
          %{number: number},
          %{files: files} do
    number = String.to_integer(number)
    stub_gitea(number, files)

    {:ok, read} = Route.cassette(fn -> Gitea.changed_files("#{@repo}#758", number) end)
    assert read == files

    {:ok, required} = Route.cassette(fn -> Gitea.required_checks(@repo, "master", read) end)
    {:ok, %{required: required}}
  end

  defthen ~r/^"Visual landing \/ visual-landing \(pull_request\)" is not among them\z/,
          _,
          %{required: required} do
    refute "Visual landing / visual-landing (pull_request)" in required
    assert "PR QA / test (pull_request)" in required
  end

  defthen ~r/^"Visual landing \/ visual-landing \(pull_request\)" is among them\z/,
          _,
          %{required: required} do
    assert "Visual landing / visual-landing (pull_request)" in required
    assert "PR QA / test (pull_request)" in required
  end

  # Gitea answers the folder of CI files, each CI file, and the files that pull request `number` changes.
  defp stub_gitea(number, files) do
    Test.stub(Gitea, fn conn ->
      {status, body} = answer(conn.request_path, number, files)
      conn |> Conn.put_status(status) |> Test.json(body)
    end)
  end

  defp answer(request, number, files) do
    ci_files = %{@path => @workflow, @qa_path => @qa}

    case String.split(request, "/contents/", parts: 2) do
      [_repo, ".gitea/workflows"] ->
        {200, Enum.map(Map.keys(ci_files), &entry/1)}

      [_repo, path] when is_map_key(ci_files, path) ->
        {200, %{"content" => Base.encode64(ci_files[path])}}

      _other ->
        pull_files(request, number, files)
    end
  end

  defp pull_files(request, number, files) do
    if String.ends_with?(request, "/pulls/#{number}/files"),
      do: {200, Enum.map(files, &%{"filename" => &1})},
      else: {404, %{"message" => "not found"}}
  end

  defp entry(path), do: %{"type" => "file", "name" => Path.basename(path), "path" => path}
end
