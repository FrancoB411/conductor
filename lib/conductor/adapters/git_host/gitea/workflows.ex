defmodule Conductor.Adapters.GitHost.Gitea.Workflows do
  @moduledoc """
  Reads one CI file of `.gitea/workflows/` for the Gitea module (conductor#122): the name of each job that runs on a
  pull request, as Gitea names the job's commit status, `<workflow name> / <job name> (pull_request)`. The workflow
  name is the file's `name`, else its path, as Gitea Actions names it. The job name is the job's `name`, else its key.

  A file that runs on no `pull_request` event, or that is no valid YAML, gives no job: CI on master then holds no
  check that a pull request waits on.

  A file whose `pull_request` event has a `paths:` or `paths-ignore:` filter gives its jobs only when the filter starts
  it on the files that the pull request changes (conductor#449, `Conductor.Adapters.GitHost.Gitea.PathFilter`). When
  those files are not known, it gives every job.

  A job with a `matrix` gives one status for each of its runs, which this reader cannot name: it leaves the job out, so
  no Card waits on a name that Gitea never writes.
  """

  alias Conductor.Adapters.GitHost.Gitea.PathFilter

  @event "pull_request"

  @doc """
  The status name of each job of the CI file at `path`, with the text `text`, that runs on a pull request that changes
  `files`; `:unknown` files keep every job.
  """
  @spec required(String.t(), String.t(), PathFilter.files()) :: [String.t()]
  def required(path, text, files \\ :unknown) do
    case YamlElixir.read_from_string(text) do
      {:ok, %{"jobs" => jobs} = workflow} when is_map(jobs) ->
        if on_pull_request?(workflow, files), do: names(workflow, path, jobs), else: []

      _no_workflow ->
        []
    end
  end

  defp names(workflow, path, jobs) do
    title = workflow_name(workflow, path)

    for {key, job} <- Enum.sort(jobs),
        is_map(job),
        not matrix?(job),
        do: "#{title} / #{job_name(job, key)} (#{@event})"
  end

  # YAML 1.1 reads the key `on` as true, and YamlElixir follows it; both forms count. The event's path filters apply to
  # the changed files.
  defp on_pull_request?(workflow, files) do
    case Map.get(workflow, "on", Map.get(workflow, true)) do
      @event -> true
      events when is_list(events) -> @event in events
      %{@event => event} -> PathFilter.runs?(event, files)
      _other -> false
    end
  end

  defp workflow_name(%{"name" => name}, _path) when is_binary(name) and name != "", do: name
  defp workflow_name(_workflow, path), do: path

  defp job_name(%{"name" => name}, _key) when is_binary(name) and name != "", do: name
  defp job_name(_job, key), do: key

  defp matrix?(%{"strategy" => %{"matrix" => _matrix}}), do: true
  defp matrix?(_job), do: false
end
