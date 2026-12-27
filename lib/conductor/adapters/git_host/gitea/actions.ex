defmodule Conductor.Adapters.GitHost.Gitea.Actions do
  @moduledoc """
  Turns the runs and the jobs of Gitea Actions into those of the GitHost Adapter (conductor#670), and gives the CI result
  and the Card of a commit of master (conductor#777). The functions are pure.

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

  @doc """
  The CI result of a commit of master over the jobs `names`, and its failed jobs (conductor#777), from `states`, the state
  of each job that reported a status. A job with no status yet keeps the result pending. A cancelled job gives no result:
  Gitea cancels the run of a commit of master at a newer commit.

      iex> alias Conductor.Adapters.GitHost.Gitea.Actions
      iex> names = ["PR QA / laws (push)", "PR QA / suite (push)"]
      iex> Actions.master_ci(names, %{"PR QA / laws (push)" => :passed, "PR QA / suite (push)" => :passed})
      %{ci: "success", failed: []}
      iex> Actions.master_ci(names, %{"PR QA / laws (push)" => :running, "PR QA / suite (push)" => :failed})
      %{ci: "failure", failed: ["PR QA / suite (push)"]}
      iex> Actions.master_ci(names, %{"PR QA / laws (push)" => :passed})
      %{ci: "pending", failed: []}
      iex> Actions.master_ci(names, %{"PR QA / laws (push)" => :passed, "PR QA / suite (push)" => :cancelled})
      %{ci: nil, failed: []}
      iex> Actions.master_ci(names, %{"Publish / publish (push)" => :failed})
      %{ci: nil, failed: []}
  """
  @spec master_ci([String.t()], %{String.t() => :passed | :failed | :cancelled | :running}) ::
          %{ci: String.t() | nil, failed: [String.t()]}
  def master_ci(names, states) do
    states = Map.take(states, names)

    %{
      ci: ci(names, states, Map.values(states)),
      failed: for({name, :failed} <- Enum.sort(states), do: name)
    }
  end

  defp ci(_names, _states, []), do: nil

  defp ci(names, states, values) do
    cond do
      :failed in values -> "failure"
      :cancelled in values -> nil
      Enum.all?(names, &(states[&1] == :passed)) -> "success"
      true -> "pending"
    end
  end

  @doc """
  The Card of `repo` whose merge made `commit`, a commit of master, or nil (conductor#777). Gitea names the branch at the
  end of the first line of the message of a merge, and the branch of a Card is `<anything>/<number>-<anything>`.

      iex> commit = &%{"commit" => %{"message" => &1}}
      iex> message = "Merge pull request 'Text from a/1-b into master' (#788) from engineer/783-late into master"
      iex> Conductor.Adapters.GitHost.Gitea.Actions.merged_card("conductor", commit.(message))
      "conductor#783"
      iex> Conductor.Adapters.GitHost.Gitea.Actions.merged_card("conductor", commit.("Fix a word"))
      nil
  """
  @spec merged_card(String.t(), map()) :: String.t() | nil
  def merged_card(repo, commit) do
    line = (get_in(commit, ["commit", "message"]) || "") |> String.split("\n", parts: 2) |> hd()

    case Regex.run(~r{\(#\d+\) from (?:\S*/)?(\d+)-\S* into master\s*\z}, line) do
      [_all, number] -> "#{repo}##{number}"
      nil -> nil
    end
  end

  # The Unix seconds of a time of Gitea; nil for none, and for the 1970-01-01 of a time that did not come.
  defp unix(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, at, _offset} -> if DateTime.to_unix(at) > 0, do: DateTime.to_unix(at)
      {:error, _malformed} -> nil
    end
  end

  defp unix(_none), do: nil
end
