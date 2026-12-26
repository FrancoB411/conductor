defmodule Conductor.Adapters.GitHost.Gitea.Actions do
  @moduledoc """
  Turns the runs and the jobs of Gitea Actions into those of the GitHost Adapter (conductor#670). The functions are pure.

  Gitea calls a job `queued` while it waits for a runner, and `waiting` while it waits for another job. It writes the
  time 1970-01-01 for a job that did not start.
  """

  alias Conductor.Adapters.GitHost

  @statuses %{"queued" => :queued, "in_progress" => :running, "completed" => :done}

  @doc "Whether `repo`, a repo of Gitea's list, runs Actions: not an archived one."
  @spec on?(map()) :: boolean()
  def on?(repo), do: repo["has_actions"] != false and repo["archived"] != true

  @doc """
  The run `run` of `repo`, as Gitea lists it. Its `path` is the file of the workflow and the ref, such as
  `pr-qa.yml@refs/pull/7/head`.

      iex> run = %{"id" => 7, "path" => "pr-qa.yml@refs/pull/7/head", "status" => "completed", "created_at" => "1970-01-01T00:01:00Z"}
      iex> Conductor.Adapters.GitHost.Gitea.Actions.run(%{"name" => "conductor", "default_branch" => "master"}, run)
      %{repo: "conductor", branch: "master", id: 7, file: "pr-qa.yml", created_at: 60, over?: true}
  """
  @spec run(map(), map()) :: GitHost.ci_run()
  def run(repo, run),
    do: %{
      repo: repo["name"],
      branch: repo["default_branch"] || "master",
      id: run["id"],
      file: run["path"] |> String.split("@") |> hd() |> Path.basename(),
      created_at: unix(run["created_at"]) || 0,
      over?: run["status"] == "completed"
    }

  @doc "The job `job`, as Gitea lists it for a run."
  @spec job(map()) :: GitHost.ci_job()
  def job(job),
    do: %{
      name: job["name"],
      status: Map.get(@statuses, job["status"], :blocked),
      conclusion: job["conclusion"],
      started_at: unix(job["started_at"]),
      ended_at: unix(job["completed_at"]),
      again?: (job["run_attempt"] || 1) > 1
    }

  # The Unix seconds of a time of Gitea; nil for none, and for the 1970-01-01 of a time that did not come.
  defp unix(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, at, _offset} -> if DateTime.to_unix(at) > 0, do: DateTime.to_unix(at)
      {:error, _malformed} -> nil
    end
  end

  defp unix(_none), do: nil
end
