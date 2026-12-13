defmodule Conductor.Adapters.GitHost.Gitea.CiReports do
  @moduledoc """
  Finds each required check that Gitea never reports (conductor#402). `Conductor.Adapters.GitHost.Gitea.Workflows`
  makes each job of a CI file that runs on `pull_request` a required check. Gitea writes a status for a job that its
  own `if` skips, but none for a job that needs a skipped job: that job never starts, so the check never reports, and
  each pull request stops at RequiredChecksReported.

  A job is skipped on every pull request when its `if` has an `&&` clause on the event name that is false for the
  event `pull_request`, such as `gitea.event_name == 'push'` or `gitea.event_name != 'pull_request'`. An `if` with
  `||` or any other form counts as one that can hold, so this check finds only the sure cases.
  """

  alias Conductor.Adapters.GitHost.Gitea.Workflows

  @event "pull_request"
  @clause ~r/^\s*(?:gitea|github)\.event_name\s*(==|!=)\s*'([^']*)'\s*\z/

  @doc """
  The key of each job of the CI file with the text `text` that Gitea gives no status on a pull request: a job that
  needs, also through other jobs, a job that every pull request skips. A file that gives no required check
  (`Workflows.required/2`) gives none.
  """
  @spec unreported(String.t()) :: [String.t()]
  def unreported(text) do
    jobs = text |> YamlElixir.read_from_string!() |> Map.get("jobs", %{})

    if Workflows.required("ci.yml", text, :unknown) == [] do
      []
    else
      for {key, _job} <- Enum.sort(jobs), waits_on_skipped?(jobs, key, []), do: key
    end
  end

  @doc "True when the `if` text `condition` is false for each pull request event."
  @spec skipped_on_pull_request?(term()) :: boolean()
  def skipped_on_pull_request?(condition) when is_binary(condition) do
    not String.contains?(condition, "||") and
      condition |> String.split("&&") |> Enum.any?(&false_on_pull_request?/1)
  end

  def skipped_on_pull_request?(_condition), do: false

  defp false_on_pull_request?(clause) do
    case Regex.run(@clause, clause) do
      [_, "==", event] -> event != @event
      [_, "!=", event] -> event == @event
      nil -> false
    end
  end

  defp waits_on_skipped?(jobs, key, seen) do
    needs = jobs |> Map.get(key, %{}) |> needs()

    Enum.any?(needs -- seen, fn need ->
      skipped_on_pull_request?(get_in(jobs, [need, "if"])) or
        waits_on_skipped?(jobs, need, [key | seen])
    end)
  end

  defp needs(job) when is_map(job), do: job |> Map.get("needs") |> List.wrap()
  defp needs(_job), do: []
end
