defmodule Conductor.Architecture.PublishGithubNeedsHistoryScanTest do
  @moduledoc """
  The history scan of every commit runs before the commit goes public (conductor#376, conductor#398). The one job that
  pushes to GitHub, publish-github of Publish to GitHub, runs only on a push to master, and needs the job history-scan:
  Gitea Actions runs it only when that scan passed. An `if` with a status function, such as `always()`, would run it
  after a failed scan too, so the test refuses one. The history scan installs gitleaks with the pin of the Secret Scan,
  which PR QA installs for the scenario of conductor#376.
  """
  use ExUnit.Case, async: true

  @workflow ".gitea/workflows/publish-github.yml"
  @script "scripts/publish-github.exs"

  test "the job publish-github runs only on a push to master, and needs the history scan" do
    workflow = YamlElixir.read_from_file!(@workflow)
    triggers = Map.get(workflow, "on", Map.get(workflow, true))
    jobs = workflow["jobs"]
    job = jobs["publish-github"]

    assert get_in(triggers, ["push", "branches"]) == ["master"]
    assert "history-scan" in List.wrap(job["needs"])
    assert job["if"] == "gitea.event_name == 'push' && gitea.ref == 'refs/heads/master'"
    refute job["if"] =~ ~r/always\(|failure\(|cancelled\(|continue-on-error/
    refute Map.has_key?(job, "continue-on-error")
    # The history scan itself runs on each event of the workflow.
    refute Map.has_key?(jobs["history-scan"], "if")
  end

  test "the history scan installs gitleaks with the pin of the Secret Scan" do
    assert install(@workflow) == install(".gitea/workflows/secret-scan.yml")
  end

  test "no other job and no other workflow runs the publish script" do
    runners =
      for path <- Path.wildcard(".gitea/workflows/*.{yml,yaml}"),
          {name, job} <- path |> YamlElixir.read_from_file!() |> Map.get("jobs", %{}),
          step <- Map.get(job, "steps", []),
          String.contains?(step["run"] || "", @script),
          do: {path, name}

    assert runners == [{@workflow, "publish-github"}]
  end

  defp install(path) do
    [pin] = Regex.run(~r/scripts\/install-gitleaks\.sh \S+ [0-9a-f]{64}/, File.read!(path))
    pin
  end
end
