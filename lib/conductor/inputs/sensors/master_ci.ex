defmodule Conductor.Inputs.Sensors.MasterCI do
  @moduledoc """
  Reads the CI result of the newest commits of master (conductor#777), on its own Poller, through the GitHost Adapter. It
  sends one `MasterCI` Fact for each repo that merges without a second CI run (`config :conductor,
  :merge_without_second_ci`), and for the repo of Conductor itself, whose green commits Deploy takes.

  A read that fails sends no Fact for its repo, and `read/0` gives the error.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.MasterCI
  alias Conductor.Runtime.StateKeeper

  require Logger

  @doc "Reads master of each repo once, and sends each read to the StateKeeper as one Fact."
  @spec read() :: :ok | {:error, term()}
  def read do
    repos = Enum.uniq([own_repo() | Application.fetch_env!(:conductor, :merge_without_second_ci)])
    Enum.reduce(repos, :ok, fn repo, result -> with :ok <- read(repo), do: result end)
  end

  defp read(repo) do
    case GitHost.master_commits(repo) do
      {:ok, commits} ->
        StateKeeper.update(%MasterCI{repo: repo, master_commits: commits})

      {:error, why} ->
        Logger.error("The MasterCI Sensor could not read master of #{repo}: #{inspect(why)}")
        {:error, why}
    end
  end

  defp own_repo, do: Application.fetch_env!(:conductor, Conductor.Runtime.Deploy)[:repo]
end
