defmodule Conductor.FingerprintLists do
  @moduledoc """
  The fingerprint lists check (guides/architecture/modules.md, `test/architecture/`; conductor#71). Each CheckStep names
  the Facts it reads in `facts/0`, and the Fingerprinter hashes only those Facts. So the StateKeeper reuses a saved
  result while the named Facts stay the same. A CheckStep that names no Facts, or reads a Fact it does not name, makes
  the StateKeeper reuse a result for inputs the CheckStep did not see. The check fails on each such module, and names
  it.
  """

  # Its own top-level boundary: only the tests call it, and it builds the sample Facts of Core.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core],
    exports: []

  alias Conductor.Core.Facts.FailedCommits
  alias Conductor.Core.Facts.PullRequest

  @prefix "Elixir.Conductor.Core.Lifecycle.CheckSteps."

  @doc "Every CheckStep module of the app: each module of lib/ under `Conductor.Core.Lifecycle.CheckSteps`."
  @spec check_steps() :: [module()]
  def check_steps do
    {:ok, modules} = :application.get_key(:conductor, :modules)
    Enum.filter(modules, &String.starts_with?(Atom.to_string(&1), @prefix))
  end

  @doc """
  `:ok`, or `{:error, message}` that names each module of `modules` that names no Facts, or whose result changes on
  one of `samples` when the StateKeeper keeps only the Facts it names.
  """
  @spec check([module()], [map()]) :: :ok | {:error, String.t()}
  def check(modules, samples \\ samples()) do
    {unnamed, named} = Enum.split_with(modules, &(not names_facts?(&1)))
    misnamed = Enum.reject(named, &reads_only_named?(&1, samples))

    case message(unnamed, "name no Facts they read (facts/0)") ++
           message(misnamed, "read a Fact they do not name in facts/0") do
      [] -> :ok
      lines -> {:error, Enum.join(lines, "\n")}
    end
  end

  defp names_facts?(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :facts, 0) and
      match?([_ | _], module.facts()) and Enum.all?(module.facts(), &is_atom/1)
  end

  defp reads_only_named?(module, samples),
    do: Enum.all?(samples, &(module.check(&1) == module.check(Map.take(&1, module.facts()))))

  defp message([], _problem), do: []

  defp message(modules, problem),
    do: ["These CheckSteps #{problem}: " <> Enum.map_join(modules, ", ", &inspect/1)]

  # The Facts of a Card in every Board column and every state of its pull request, with and without failed commits.
  defp samples do
    open = %PullRequest{card: "c#1", number: 7, head: "c1", ci: "pending"}

    pull_requests = [
      nil,
      %PullRequest{card: "c#1"},
      open,
      %{open | ci: "failure"},
      %{open | ci: "success"},
      %{open | ci: "success", merged: true}
    ]

    for column <- [nil, "Draft", "Build", "Review", "Done"],
        pull_request <- pull_requests,
        failed <- [nil, %FailedCommits{number: 7, heads: ["c1"]}],
        do:
          [column: column, pull_request: pull_request, failed_commits: failed]
          |> Enum.reject(&is_nil(elem(&1, 1)))
          |> Map.new()
  end
end
