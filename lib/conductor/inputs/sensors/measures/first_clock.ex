defmodule Conductor.Inputs.Sensors.Measures.FirstClock do
  @moduledoc """
  The read of the Measures Sensor's loop (conductor#685): it waits for the StateKeeper's first Clock Fact, then reads
  (`Conductor.Inputs.Sensors.Measures.read/0`). Before that Fact, as at a start or after a restart of the StateKeeper,
  the StateKeeper gives no period, or does not answer. So the read at a start is not lost, and the tray fills within a
  minute of the start, not at the next read 10 minutes later.
  """

  require Logger

  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Runtime.Poller
  alias Conductor.Runtime.StateKeeper

  # The pause between two asks for the first Clock Fact, in ms.
  @every 100

  @doc """
  Waits for the StateKeeper's first Clock Fact, `limit` milliseconds at most, then reads. It asks the StateKeeper
  every 100 ms, and reads at once when the Fact is there. At the limit with no Fact it logs one warning and reads in
  any case: the StateKeeper's answer then decides. It gives the result of `Conductor.Inputs.Sensors.Measures.read/0`.
  """
  @spec read(non_neg_integer()) :: :ok | {:error, term()}
  def read(limit) do
    with {:error, last} <- Poller.wait_until(&clock/0, every: @every, limit: limit) do
      Logger.warning(
        "The Measures Sensor waited #{limit} ms for the first Clock Fact, and reads with none: #{inspect(last)}"
      )
    end

    Measures.read()
  end

  # `:ok` once the StateKeeper has a Clock Fact: it then gives at least the tray's window.
  defp clock do
    case StateKeeper.measures_due() do
      {:ok, [_today | _due]} -> :ok
      other -> {:error, other}
    end
  end
end
