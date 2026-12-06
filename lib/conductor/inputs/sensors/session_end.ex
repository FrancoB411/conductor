defmodule Conductor.Inputs.Sensors.SessionEnd do
  @moduledoc """
  The SessionEnd Sensor (conductor#117; guides/architecture/tool-policy.md, section 5): a push Sensor that the API
  calls when the wrapper of an Engineer session sends the end of the session. It reads the tokens of the session
  through the AI Session Adapter, from the AI Coding Tool's own record, takes the time of the end from the Clock, and
  sends one `SessionEnd` Fact of the Card to the StateKeeper.

  A token count that fails still records the end, with no tokens, and logs why: the exit matters most, as Conductor
  learns nothing else of a session that crashed.
  """

  alias Conductor.Adapters.AISession, as: Adapter
  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Runtime.StateKeeper

  require Logger

  @doc """
  Records the end of a session of the Engineer of `card`: the AI Coding Tool ended with `exit_code`, and the session
  started at `started_at` (Unix seconds). Gives the Fact it recorded.
  """
  @spec record(String.t(), 0..255, integer()) :: {:ok, SessionEnd.t()}
  def record(card, exit_code, started_at) do
    fact = %SessionEnd{
      card: card,
      exit_code: exit_code,
      started_at: started_at,
      ended_at: Clock.now(),
      tokens: tokens(card, started_at)
    }

    :ok = StateKeeper.update(fact)
    {:ok, fact}
  end

  defp tokens(card, since) do
    case Adapter.token_use(card, since) do
      {:ok, tokens} ->
        tokens

      {:error, reason} ->
        Logger.warning(
          "the SessionEnd Sensor could not count the tokens of the session of #{card}: #{inspect(reason)}"
        )

        nil
    end
  end
end
