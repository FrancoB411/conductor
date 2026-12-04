defmodule Conductor.Runtime.Deploy.Migrations do
  @moduledoc """
  The migrations that a copy runs right after it takes the lock, before it starts its work (`Deploy.Lock`,
  conductor#109, ADR 0038): the migrations in the copy's `priv/repo/migrations`, on its started Repo, the one
  database of both copies.

  `config :conductor, Conductor.Runtime.Deploy, migrate: [...]` gives options of `Ecto.Migrator.run/4` on top:
  production gives none. The tests give `:migrations`, a list of `{version, module}` in place of the folder, and
  `:dynamic_repo`, the Repo of the SQLite file of their Deploy home.
  """

  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Standby

  @doc """
  Runs every migration that has not run in the copy at `commit`: `:ok`, or `{:error, why}` when one raises or exits.
  A failure goes to the failed-commit file, as a failed Deploy does, so the next look shows why no copy works.
  """
  @spec run(String.t()) :: :ok | {:error, String.t()}
  def run(commit) do
    with {:error, why} = error <- migrate() do
      :ok = Standby.record_failed(commit, "the migrations after the hand-over failed: #{why}")
      error
    end
  end

  defp migrate do
    [repo] = Application.fetch_env!(:conductor, :ecto_repos)

    {source, opts} =
      Keyword.pop_lazy(Copy.config(:migrate), :migrations, fn ->
        Ecto.Migrator.migrations_path(repo)
      end)

    _versions = Ecto.Migrator.run(repo, source, :up, [all: true] ++ opts)
    :ok
  rescue
    e -> {:error, Exception.message(e)}
  catch
    :exit, why -> {:error, "the migrations exited: #{inspect(why)}"}
  end
end
