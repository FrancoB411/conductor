defmodule Conductor.Inputs.Sensors.Measures do
  @moduledoc """
  Reads what the Performance measures need from the outside world (conductor#94; `Conductor.Core.Measures`), on its own
  Poller. At each read it asks the StateKeeper which periods are due and not saved yet: the UTC day before the last
  Clock Fact, and the ISO week before its week. For each one it reads, through the GitHost Adapter, who moved each Card
  merged in the period and who merged it, and through the AI Session Adapter, the prompts of the TechLead chat log in
  the period, of which it counts those that `Conductor.Core.EngineerState.from/2` names as the Owner's (conductor#524). It sends them as one `MeasureInputs` Fact, from which the StateKeeper computes the
  measures and saves them. It takes the time from the StateKeeper, never from the system: the Clock is the one reader
  of the time (conductor#126).

  The Owner's Gitea login (`config :conductor, Conductor.Inputs.Sensors.Measures, owner_login:`) tells the Owner's moves
  and merges from those of the TechLead and Conductor.

  A failed read of the Git host saves nothing: the next read tries the period again. A chat log that cannot be read
  gives the Owner's messages as not measured, so the other measures of the period are saved.
  """

  require Logger

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Core.EngineerState
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Runtime.StateKeeper

  @doc "Reads and sends the inputs of each due period, once each. A failed read logs one line and sends nothing."
  @spec read() :: :ok
  def read do
    case StateKeeper.measures_due() do
      {:ok, due} ->
        Enum.each(due, &read_period/1)

      {:error, reason} ->
        Logger.error("The Measures Sensor could not read the due periods: #{inspect(reason)}")
    end
  end

  defp read_period(%{period: period, from: from, to: to, cards: cards}) do
    case histories(cards) do
      {:ok, histories} ->
        fact = %MeasureInputs{
          period: period,
          from: from,
          to: to,
          histories: histories,
          owner_messages: owner_messages(from, to)
        }

        StateKeeper.update(fact)

      {:error, reason} ->
        Logger.error(
          "The Measures Sensor could not read the Cards of #{period}: #{inspect(reason)}"
        )
    end
  end

  defp histories(cards) do
    Enum.reduce_while(cards, {:ok, %{}}, fn card, {:ok, histories} ->
      case GitHost.history(card) do
        {:ok, history} -> {:cont, {:ok, Map.put(histories, card, of_owner(history))}}
        {:error, reason} -> {:halt, {:error, {card, reason}}}
      end
    end)
  end

  defp of_owner(%{moves: moves, merged_by: merged_by}) do
    owner = owner_login()
    %{owner_moves: Enum.count(moves, &(&1 == owner)), owner_merged?: merged_by == owner}
  end

  # The prompts of the Owner in the TechLead chat log from `from` (included) to `to` (excluded).
  defp owner_messages(from, to) do
    case AISession.prompts(DateTime.to_unix(from)) do
      {:ok, prompts} ->
        Enum.count(prompts, &(&1.at < DateTime.to_unix(to) and owner?(&1.text)))

      {:error, reason} ->
        Logger.error(
          "The Measures Sensor could not read the TechLead chat log: #{inspect(reason)}"
        )

        :not_measured
    end
  end

  defp owner?(text), do: EngineerState.from("UserPromptSubmit", %{"prompt" => text}) == "owner"

  defp owner_login,
    do: Application.fetch_env!(:conductor, __MODULE__)[:owner_login] || raise("no owner_login")
end
