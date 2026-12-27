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
  def required(path, text, files) do
    case YamlElixir.read_from_string(text) do
      {:ok, %{"jobs" => jobs} = workflow} when is_map(jobs) ->
        if on_pull_request?(workflow, files), do: names(workflow, path, jobs, @event), else: []

      _no_workflow ->
        []
    end
  end

  @doc ~S"""
  The status name of each job of the CI file at `path`, with the text `text`, that tests a commit of master
  (conductor#777): the file runs on a pull request and at each push to master. A file that runs at a push only, such as
  the publish to GitHub, tests nothing that a pull request must pass, so it gives none.

      iex> text = "name: PR QA\non: {pull_request: {}, push: {branches: [master]}}\njobs:\n  suite: {}"
      iex> Conductor.Adapters.GitHost.Gitea.Workflows.on_master("pr-qa.yml", text)
      ["PR QA / suite (push)"]
      iex> Conductor.Adapters.GitHost.Gitea.Workflows.on_master("publish.yml", String.replace(text, "pull_request: {}, ", ""))
      []
      iex> Conductor.Adapters.GitHost.Gitea.Workflows.on_master("pr-qa.yml", String.replace(text, "[master]", "[release]"))
      []
  """
  @spec on_master(String.t(), String.t()) :: [String.t()]
  def on_master(path, text) do
    case YamlElixir.read_from_string(text) do
      {:ok, %{"jobs" => jobs} = workflow} when is_map(jobs) ->
        if on_pull_request?(workflow, :unknown) and on_push?(events(workflow)),
          do: names(workflow, path, jobs, "push"),
          else: []

      _no_workflow ->
        []
    end
  end

  defp on_push?(%{"push" => %{"branches" => branches}}), do: "master" in List.wrap(branches)
  defp on_push?(%{"push" => _every_branch}), do: true
  defp on_push?(events) when is_list(events), do: "push" in events
  defp on_push?(_events), do: false

  @doc """
  The name of the workflow in the CI file at `path`, with the text `text`, and the names of the jobs that each of its
  jobs needs, by its name (conductor#670). A file that is no valid workflow gives its path, and no jobs.

      iex> text = "name: PR QA\\njobs:\\n  image: {}\\n  laws: {name: The laws, needs: image}"
      iex> Conductor.Adapters.GitHost.Gitea.Workflows.needs("pr-qa.yml", text)
      %{name: "PR QA", needs: %{"image" => [], "The laws" => ["image"]}}
      iex> Conductor.Adapters.GitHost.Gitea.Workflows.needs("gone.yml", "")
      %{name: "gone.yml", needs: %{}}
  """
  @spec needs(String.t(), String.t()) :: %{
          name: String.t(),
          needs: %{String.t() => [String.t()]}
        }
  def needs(path, text) do
    case YamlElixir.read_from_string(text) do
      {:ok, %{"jobs" => jobs} = workflow} when is_map(jobs) ->
        %{name: workflow_name(workflow, path), needs: needed(jobs)}

      _no_workflow ->
        %{name: path, needs: %{}}
    end
  end

  # The names of the needed jobs of each job. `needs` holds the keys of the jobs, or one key.
  defp needed(jobs) do
    names = for {key, %{} = job} <- jobs, into: %{}, do: {key, job_name(job, key)}

    for {key, %{} = job} <- jobs,
        into: %{},
        do: {names[key], job["needs"] |> List.wrap() |> Enum.map(&Map.get(names, &1, &1))}
  end

  defp names(workflow, path, jobs, event) do
    title = workflow_name(workflow, path)

    for {key, job} <- Enum.sort(jobs),
        is_map(job),
        not matrix?(job),
        do: "#{title} / #{job_name(job, key)} (#{event})"
  end

  # YAML 1.1 reads the key `on` as true, and YamlElixir follows it; both forms count.
  defp events(workflow), do: Map.get(workflow, "on", Map.get(workflow, true))

  # The event's path filters apply to the changed files.
  defp on_pull_request?(workflow, files) do
    case events(workflow) do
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
