defmodule ConductorWeb.Progress do
  @moduledoc """
  What the Progress page shows (conductor#182), read through the Queries of the API with the Owner's Scope;
  `ConductorWeb.ProgressRows` puts it into the words and numbers of its parts (`ConductorWeb.ScreenComponents`). It
  computes no measure and no list: each fact comes from its one Query.

  - The lanes: `Queries.Lanes`, with the newest line of each Card's Action log (`Queries.ActionLog`).
  - The Owner's to-do list (the Delays) and the TechLead's (the Waits under budget): `Queries.ToDo`, once with each
    Role's Scope.
  - The roadmap graph, with the neighbours of each open Card for the dependency tray, and the daily burn-down of its
    milestone: `Queries.Roadmap`.
  - The nine Performance measures and their trend over the last 4 weeks: `Queries.Performance.weeks/2`, in the words
    of `ConductorWeb.ProgressMeasures`.
  """

  alias Conductor.Inputs.API.Queries.ActionLog
  alias Conductor.Inputs.API.Queries.Lanes
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.API.Queries.Roadmap
  alias Conductor.Inputs.API.Queries.ToDo
  alias Conductor.Scope
  alias ConductorWeb.ProgressRows

  # The weeks of the trend of each measure.
  @weeks 4

  @doc "What the page shows before its first read: nothing."
  @spec empty() :: map()
  def empty,
    do:
      ProgressRows.of(%{
        now: nil,
        lanes: [],
        owner: [],
        tech_lead: [],
        roadmap: %{
          milestone: nil,
          titles: %{},
          ready: [],
          one: [],
          more: [],
          cards: %{},
          draft: {"Draft", :not_running}
        },
        days: [],
        weeks: []
      })

  @doc """
  What the page shows for `scope`, the Owner's Scope: `{:ok, data}`, or `{:error, reason}` when a Query fails, such as
  a StateKeeper that does not answer.
  """
  @spec load(Scope.t()) :: {:ok, map()} | {:error, term()}
  def load(%Scope{} = scope) do
    with {:ok, lanes} <- lanes(scope),
         {:ok, roadmap} <- roadmap(scope),
         {:ok, to_do} <- to_do(scope),
         {:ok, weeks} <- Performance.weeks(scope, @weeks),
         do:
           {:ok,
            ProgressRows.of(
              lanes
              |> Map.merge(roadmap)
              |> Map.merge(to_do)
              |> Map.put(:weeks, weeks)
            )}
  end

  # The lanes, each with the newest line of its Card's Action log, and the time of the last Clock Fact.
  defp lanes(scope) do
    with {:ok, %{now: now, lanes: lanes}} <- Lanes.run(scope),
         {:ok, lanes} <- each(lanes, &with_line(scope, &1)),
         do: {:ok, %{now: now, lanes: lanes}}
  end

  defp roadmap(scope) do
    with {:ok, roadmap} <- Roadmap.graph(scope),
         {:ok, %{days: days}} <- Roadmap.burn_down(scope),
         do: {:ok, %{roadmap: roadmap, days: days}}
  end

  # The Owner's to-do list and the TechLead's.
  defp to_do(scope) do
    with {:ok, %{items: owner}} <- ToDo.run(scope),
         {:ok, %{items: tech_lead}} <- ToDo.run(tech_lead()),
         do: {:ok, %{owner: owner, tech_lead: tech_lead}}
  end

  # The TechLead's Scope, for the TechLead's to-do list: the page shows the list that the TechLead reads.
  defp tech_lead, do: Scope.for_account(Scope.tech_lead_account(), :tech_lead)

  # The lane with the newest line of its Card's Action log, nil for none.
  defp with_line(scope, lane) do
    with {:ok, %{actions: actions}} <- ActionLog.run(scope, lane.card),
         do: {:ok, Map.put(lane, :line, actions |> Enum.map(& &1.reason) |> List.last())}
  end

  # `fun` on each item of `items`, in order: `{:ok, results}`, or the first error.
  defp each(items, fun) do
    Enum.reduce_while(Enum.reverse(items), {:ok, []}, fn item, {:ok, done} ->
      case fun.(item) do
        {:ok, result} -> {:cont, {:ok, [result | done]}}
        error -> {:halt, error}
      end
    end)
  end
end
