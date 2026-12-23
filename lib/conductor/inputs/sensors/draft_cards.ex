defmodule Conductor.Inputs.Sensors.DraftCards do
  @moduledoc """
  Lists the Cards in Draft on the Board, through the GitHost Adapter, when the API asks for them: a bare number of the
  Owner's grant line, such as "build 712", can name one (`Conductor.Inputs.API.GrantCards`, conductor#713). The Board
  Sensor reads only the Cards of Build and Review, so after a start the StateKeeper holds no Card in Draft.

  It sends no Fact, and changes nothing. The reads of the Pollers alone say whether Conductor reaches Gitea.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CommandPicker

  require Logger

  # The Draft column, from the one column list of the CommandPicker (conductor#587).
  @draft hd(CommandPicker.columns(:draft, :draft))

  @doc """
  The Cards of the Draft column, as Gitea lists them now; `{:error, reason}` when Gitea answers with an error, when the
  read crashes (`:crash`), such as on a Gitea that is down, or when it runs past the `timeout` of its config, in
  milliseconds (`:timeout`). The read runs in its own process, so a hook of a session waits no longer than that.
  """
  @spec read() :: {:ok, [String.t()]} | {:error, term()}
  def read do
    task = Task.async(&read_now/0)
    limit = Application.fetch_env!(:conductor, __MODULE__)[:timeout]

    case Task.yield(task, limit) || Task.shutdown(task, :brutal_kill) do
      {:ok, answer} -> answer
      _stopped -> timed_out(limit)
    end
  end

  defp timed_out(limit) do
    Logger.warning("The read of the Draft column stopped at its time limit of #{limit} ms")
    {:error, :timeout}
  end

  # The reason of a crash stays in Conductor's log.
  defp read_now do
    GitHost.cards_in(@draft)
  catch
    kind, reason ->
      why = Exception.format_banner(kind, reason)
      Logger.warning("The read of the Draft column crashed: #{why}")
      {:error, :crash}
  end
end
