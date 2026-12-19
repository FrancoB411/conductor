defmodule ConductorWeb.Progress do
  @moduledoc """
  What the Progress page shows (conductor#182), read through the Queries of the API with the Owner's Scope;
  `ConductorWeb.ProgressRows` puts it into the words and numbers of its parts (`ConductorWeb.ScreenComponents`). It
  computes no measure and no list: each fact comes from its one Query.

  - The lanes: `Queries.Lanes`. The Engineer Card shows only its Card, so the page reads no line of an Action log
    (conductor#485).
  - The Owner's to-do list (the Delays) and the TechLead's (the Waits under budget): `Queries.ToDo`, once with each
    Role's Scope.
  - The roadmap graph, with the neighbours of each open Card for the dependency tray: `Queries.Roadmap`.
  - Today's six Performance measures by the hour: `Queries.Performance.today/1`, in the words of
    `ConductorWeb.ProgressMeasures` (conductor#581).
  """

  alias Conductor.Inputs.API.Queries.Lanes
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.API.Queries.Roadmap
  alias Conductor.Inputs.API.Queries.ToDo
  alias Conductor.Scope
  alias ConductorWeb.ProgressRows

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
          titles: %{},
          ready: [],
          one: [],
          more: [],
          cards: %{},
          draft: {"Draft", :not_running}
        },
        today: %{period: nil, hours: []}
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
         {:ok, today} <- Performance.today(scope),
         do:
           {:ok,
            ProgressRows.of(
              lanes
              |> Map.merge(roadmap)
              |> Map.merge(to_do)
              |> Map.put(:today, today)
            )}
  end

  # The lanes, and the time of the last Clock Fact.
  defp lanes(scope) do
    with {:ok, %{now: now, lanes: lanes}} <- Lanes.run(scope),
         do: {:ok, %{now: now, lanes: lanes}}
  end

  defp roadmap(scope) do
    with {:ok, roadmap} <- Roadmap.graph(scope),
         do: {:ok, %{roadmap: roadmap}}
  end

  # The Owner's to-do list and the TechLead's.
  defp to_do(scope) do
    with {:ok, %{items: owner}} <- ToDo.run(scope),
         {:ok, %{items: tech_lead}} <- ToDo.run(tech_lead()),
         do: {:ok, %{owner: owner, tech_lead: tech_lead}}
  end

  # The TechLead's Scope, for the TechLead's to-do list: the page shows the list that the TechLead reads.
  defp tech_lead, do: Scope.for_account(Scope.tech_lead_account(), :tech_lead)
end
