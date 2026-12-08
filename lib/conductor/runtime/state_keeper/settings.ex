defmodule Conductor.Runtime.StateKeeper.Settings do
  @moduledoc """
  The helper of the StateKeeper that saves the runtime Settings that the Owner sends through the API, and reads what
  the Controls page shows (conductor#203; guides/architecture/ui-and-operations.md, section 3). It checks each value
  with `Conductor.Core.EngineerLimit.check/2` and saves it in the `settings` table (`StateKeeper.SettingTable`). Each
  reader reads the table at its next pass, so Conductor does not restart.
  """

  alias Conductor.Core.EngineerLimit
  alias Conductor.Runtime.StateKeeper.MeasureTable
  alias Conductor.Runtime.StateKeeper.SettingTable

  @typedoc """
  What the Controls page shows: the Settings, whether the Owner saved any, the last move, the change failure rate with
  its percent and where it stands against the thresholds (nil for a week with no merge), and the queue.
  """
  @type controls :: %{
          settings: EngineerLimit.settings(),
          saved?: boolean(),
          change: String.t() | nil,
          rate: EngineerLimit.rate(),
          percent: integer() | nil,
          side: :over | :under | :between | nil,
          running: non_neg_integer() | nil,
          waiting: non_neg_integer() | nil
        }

  @doc """
  What the Controls page shows: the Settings, whether the Owner saved any, the sentence of the last move of the limit,
  the change failure rate of the newest week, and the counts of `queue`, the Build queue of the last pass (nil before
  the first pass).
  """
  @spec controls(%{running: non_neg_integer(), waiting: [String.t()]} | nil) ::
          {:ok, controls()} | :error
  def controls(queue) do
    with {:ok, saved} <- SettingTable.all(),
         {:ok, rate} <- MeasureTable.failure_rate() do
      settings = EngineerLimit.settings(saved)
      measured? = is_number(rate.rate)

      {:ok,
       %{
         settings: settings,
         percent: if(measured?, do: EngineerLimit.percent(rate.rate)),
         side: if(measured?, do: EngineerLimit.side(settings, rate.rate)),
         saved?: Enum.any?(EngineerLimit.names(), &is_map_key(saved, &1)),
         change: saved["limit_change"],
         rate: rate,
         running: queue && queue.running,
         waiting: queue && length(queue.waiting)
       }}
    end
  end

  @doc """
  Saves `changes` of the Settings at `now`, when each value may take it (`EngineerLimit.check/2`): `{:ok, settings}`,
  `{:error, {:invalid, reasons}}`, or `{:error, :save_failed}` when the read or the write fails.
  """
  @spec save(map(), DateTime.t() | nil) ::
          {:ok, EngineerLimit.settings()}
          | {:error, {:invalid, %{String.t() => String.t()}} | :save_failed}
  def save(changes, now) do
    with {:ok, saved} <- SettingTable.all(),
         {:ok, settings} <- EngineerLimit.check(EngineerLimit.settings(saved), changes),
         :ok <- SettingTable.save(Map.take(settings, Map.keys(changes)), now) do
      {:ok, settings}
    else
      {:error, reasons} -> {:error, {:invalid, reasons}}
      :error -> {:error, :save_failed}
    end
  end
end
