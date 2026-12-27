defmodule Conductor.Runtime.StateKeeper.MeasureReads do
  @moduledoc """
  The helper of the StateKeeper that puts together what `Conductor.Core.Measures` reads (conductor#671): a
  `MeasureInputs` Fact of the Measures Sensor, and what Conductor records itself. It also records each failed Deploy,
  which the change failure rate reads. Only `StateKeeper.PerformanceRecorder` calls it, so the StateKeeper stays the one
  owner of the tables (guides/architecture/boundary.md, rule 11).
  """

  alias Conductor.Core.Measures
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.FailedDeployTable
  alias Conductor.Runtime.StateKeeper.StopTable

  @doc """
  The inputs of `Conductor.Core.Measures` from the start of `fact`, a `MeasureInputs` Fact, to `to`: the Fact, the
  starts and the Stops of its merged Cards, the Delays, and the commits of the Deploys that failed. Each table gives one
  read. `:error` when a read fails.
  """
  @spec inputs(struct(), DateTime.t()) :: {:ok, Measures.inputs()} | :error
  def inputs(fact, to) do
    cards = fact.merges |> Enum.map(& &1.card) |> Enum.uniq()

    with {:ok, starts} <- ActionTable.starts(cards),
         {:ok, stops} <- StopTable.of_cards(cards),
         {:ok, delays} <- StopTable.delayed_between(fact.from, to),
         {:ok, failed_deploys} <- FailedDeployTable.since(fact.from) do
      {:ok,
       %{
         from: fact.from,
         to: to,
         merges: fact.merges,
         owner_messages: fact.owner_messages,
         page_loads: fact.page_loads,
         texts: fact.texts,
         starts: starts,
         stops: stops,
         delays: delays,
         failed_deploys: failed_deploys
       }}
    end
  end

  @doc """
  Records the failed Deploy of `fact`, a `DeployFailed` Fact, at `now`. It writes nothing for a Fact with no commit, and
  nothing before the first Clock Fact (`now` nil): the check of Deploy sends the Fact again at its next pass.
  """
  @spec record_failed_deploy(map(), DateTime.t() | nil) :: :ok | :error
  def record_failed_deploy(%{commit: commit, step: step}, now) when commit != nil and now != nil,
    do: FailedDeployTable.write(commit, step, now)

  def record_failed_deploy(_fact, _now), do: :ok
end
