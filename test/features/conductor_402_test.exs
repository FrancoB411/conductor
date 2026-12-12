defmodule Conductor.Features.Conductor402Test do
  # dendral/conductor#402: no pull request waits on the GitHub publish job. The first scenario reads the real CI files
  # with Workflows.required/2, as Conductor reads them at the head of a pull request. The second reads the workflow that
  # runs on a push to master, and applies the rules of Gitea Actions to it: the `on.push` branches start the workflow,
  # and a job runs only when each job it needs passed and its `if` holds for the push.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-402.feature"

  alias Conductor.Adapters.GitHost.Gitea.CiReports
  alias Conductor.Adapters.GitHost.Gitea.Workflows

  @publish ".gitea/workflows/publish-github.yml"
  @script "scripts/publish-github.exs"

  # Scenario: A pull request runs CI

  defgiven ~r/^the CI files at the head of a pull request\z/, _, _state do
    files =
      for path <- Path.wildcard(".gitea/workflows/*.{yml,yaml}"), do: {path, File.read!(path)}

    assert files != []
    {:ok, %{files: files}}
  end

  defwhen ~r/^Conductor reads the required checks\z/, _, %{files: files} do
    {:ok,
     %{
       required:
         Enum.flat_map(files, fn {path, text} -> Workflows.required(path, text, :unknown) end)
     }}
  end

  defthen ~r/^the list does not hold a publish-github check\z/, _, %{required: required} do
    assert required != []
    refute Enum.any?(required, &(&1 =~ "publish-github")), inspect(required)
    # The pull request scan of the Secret Scan stays a required check.
    assert "Secret Scan / secret-scan (pull_request)" in required
  end

  # Gitea writes a status for each required check: no job of a pull request workflow needs a job that every pull
  # request skips.
  defthen ~r/^the pull request can pass RequiredChecksReported\z/, _, %{files: files} do
    for {path, text} <- files do
      assert CiReports.unreported(text) == [],
             "#{path} has a job that Gitea never reports on a pull request"
    end
  end

  # Scenario: A push to master

  defgiven ~r/^a new commit on master\z/, _, _state do
    {:ok, %{workflow: YamlElixir.read_from_file!(@publish), push: push("master")}}
  end

  defwhen ~r/^CI runs\z/, _, %{workflow: workflow, push: push} do
    triggers = Map.get(workflow, "on", Map.get(workflow, true))
    refute Map.has_key?(triggers, "pull_request")
    assert get_in(triggers, ["push", "branches"]) == ["master"]
    {:ok, %{jobs: workflow["jobs"], starts: holds?(workflow["jobs"]["history-scan"]["if"], push)}}
  end

  defthen ~r/^the history scan runs on the full history first\z/, _, %{jobs: jobs, starts: starts} do
    scan = jobs["history-scan"]
    assert starts
    assert List.wrap(scan["needs"]) == []
    runs = Enum.map_join(scan["steps"], "\n", &(&1["run"] || ""))
    assert runs =~ ~s(gitleaks git --redact --no-banner --verbose --log-opts="--all" .)
    assert runs =~ "refs/pull/*/head"
    assert Enum.find(scan["steps"], &(&1["uses"] =~ "checkout"))["with"]["fetch-depth"] == 0
  end

  defthen ~r/^only when it passes, the publish job pushes master to GitHub\z/, _, %{jobs: jobs} do
    job = jobs["publish-github"]
    assert List.wrap(job["needs"]) == ["history-scan"]
    # A status function or continue-on-error would run the job after a failed scan too.
    refute job["if"] =~ ~r/always\(|failure\(|cancelled\(|success\(/
    refute Map.has_key?(job, "continue-on-error")
    refute Map.has_key?(jobs["history-scan"], "continue-on-error")
    assert holds?(job["if"], push("master"))
    refute holds?(job["if"], push("engineer/402-a-card"))

    refute holds?(job["if"], %{
             "gitea.event_name" => "schedule",
             "gitea.ref" => "refs/heads/master"
           })

    assert Enum.any?(job["steps"], &((&1["run"] || "") =~ @script))
  end

  defp push(branch), do: %{"gitea.event_name" => "push", "gitea.ref" => "refs/heads/" <> branch}

  # Evaluates an `if` of the form `a == 'x' && b != 'y'`; no `if` holds. Any other form fails the test, so a change to
  # the `if` that this reader cannot evaluate never passes unread.
  defp holds?(nil, _event), do: true

  defp holds?(condition, event) do
    condition
    |> String.split("&&")
    |> Enum.all?(fn clause ->
      case Regex.run(~r/^\s*([\w.]+)\s*(==|!=)\s*'([^']*)'\s*\z/, clause) do
        [_, key, "==", value] -> Map.fetch!(event, key) == value
        [_, key, "!=", value] -> Map.fetch!(event, key) != value
        nil -> flunk("an `if` of #{@publish} has a clause this test cannot evaluate: #{clause}")
      end
    end)
  end
end
