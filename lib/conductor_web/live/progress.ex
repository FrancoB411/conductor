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
  - Today's nine Performance measures by the hour: `Queries.Performance.today/1`, in the words of
    `ConductorWeb.ProgressMeasures` (conductor#581).
  - The Cards merged on each full day of the last month: `Queries.Performance.cards_per_day/1`, in the words of
    `ConductorWeb.CardsPerDay` (conductor#733).
  - The six charts of the section Capacity: `Queries.Performance.capacity/1`, in the words of
    `ConductorWeb.CapacityMeasures` (conductor#732).
  """

  alias Conductor.Inputs.API.Queries.Lanes
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.API.Queries.Roadmap
  alias Conductor.Inputs.API.Queries.ToDo
  alias Conductor.Scope
  alias ConductorWeb.ProgressRows

  require Logger

  # A load that takes longer, in ms, logs one warning line.
  @slow 2_000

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
          read?: false,
          titles: %{},
          ready: [],
          one: [],
          more: [],
          cards: %{},
          draft: {"Draft", :not_running}
        },
        today: %{period: nil, hours: []},
        days: [],
        capacity: nil
      })

  @doc """
  What the page shows for `scope`, the Owner's Scope: `{:ok, data}`, or `{:error, reason}` when a Query fails, such as
  a StateKeeper that does not answer.

  It times each read (conductor#603): it logs the time of each read at debug level, and one warning line with the time
  of each read when the load takes more than 2 seconds. So the log names a slow read.
  """
  @spec load(Scope.t()) :: {:ok, map()} | {:error, term()}
  def load(%Scope{} = scope) do
    {result, times} =
      read_all(
        [
          lanes: fn -> lanes(scope) end,
          roadmap: fn -> roadmap(scope) end,
          to_do: fn -> to_do(scope) end,
          today: fn -> today(scope) end,
          days: fn -> days(scope) end,
          capacity: fn -> capacity(scope) end
        ],
        %{},
        []
      )

    log(times)
    result
  end

  # Runs each read in order, and stops at the first that fails. Gives the result and the time of each read, in ms.
  defp read_all([], read, times), do: {{:ok, ProgressRows.of(read)}, Enum.reverse(times)}

  defp read_all([{name, read} | reads], acc, times) do
    {micros, result} = :timer.tc(read)
    ms = div(micros, 1000)
    Logger.debug("The Progress page read #{name} in #{ms} ms.")

    case result do
      {:ok, part} -> read_all(reads, Map.merge(acc, part), [{name, ms} | times])
      {:error, _reason} = error -> {error, Enum.reverse([{name, ms} | times])}
    end
  end

  # One warning line, with the time of each read, for a load of more than 2 seconds.
  defp log(times) do
    total = times |> Enum.map(&elem(&1, 1)) |> Enum.sum()

    if total > @slow do
      each = Enum.map_join(times, ", ", fn {name, ms} -> "#{name} #{ms} ms" end)
      Logger.warning("The Progress page took #{total} ms to load: #{each}.")
    end

    :ok
  end

  # The nine measures of the last 24 hours by the hour.
  defp today(scope) do
    with {:ok, today} <- Performance.today(scope), do: {:ok, %{today: today}}
  end

  # The Cards merged on each full day of the last month.
  defp days(scope) do
    with {:ok, days} <- Performance.cards_per_day(scope), do: {:ok, %{days: days}}
  end

  # The charts of the section Capacity.
  defp capacity(scope) do
    with {:ok, capacity} <- Performance.capacity(scope), do: {:ok, %{capacity: capacity}}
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
