defmodule Conductor.Runtime.StateKeeper.FailedDeployTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `failed_deploys` table (conductor#671;
  `Conductor.Runtime.Storage.FailedDeploy`). Only `StateKeeper.MeasureReads` calls it, so the StateKeeper stays
  the one owner of the table (guides/architecture/boundary.md, rule 11).

  No function raises (`StateKeeper.Safely`): a failed read or write gives `:error` and one error line in the log. The
  check of Deploy sends the last failure again at its next pass, so a failed write is tried again.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.FailedDeploy
  alias Conductor.Runtime.Storage.Repo

  # The days that the table keeps a failed Deploy: the longest period of the measures is a week.
  @keep_days 30

  @doc """
  Records that the Deploy of `commit` failed at `step`, at `at`, once for each commit: a second write of a commit keeps
  the first. Then deletes the rows older than #{@keep_days} days.
  """
  @spec write(String.t(), String.t() | nil, DateTime.t()) :: :ok | :error
  def write(commit, step, at) do
    at = DateTime.truncate(at, :second)
    oldest = DateTime.add(at, -@keep_days, :day)

    result =
      Safely.run("record the failed Deploy of #{commit}", fn ->
        Repo.insert!(%FailedDeploy{commit: commit, step: step, at: at}, on_conflict: :nothing)
        Repo.delete_all(from(row in FailedDeploy, where: row.at < ^oldest))
      end)

    if result == :error, do: :error, else: :ok
  end

  @doc "The commit of each Deploy that failed from `from` on."
  @spec since(DateTime.t()) :: {:ok, [String.t()]} | :error
  def since(from) do
    Safely.run("read the failed Deploys", fn ->
      Repo.all(from(row in FailedDeploy, where: row.at >= ^from, select: row.commit))
    end)
  end
end
