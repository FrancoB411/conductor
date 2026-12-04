defmodule Conductor.Runtime.Deploy.Migrations do
  @moduledoc """
  The migrations that a copy runs right after it takes the lock, before it starts its work (`Deploy.Lock`,
  conductor#109, ADR 0036): the copy's own migrations, from its `priv/repo/migrations`, on its started Repo, the one
  database of both copies.

  `config :conductor, Conductor.Runtime.Deploy, migrate: [...]` gives options of `Ecto.Migrator.run/4` on top:
  production gives none. The tests give `:migrations`, a list of `{version, module}` in place of the folder, and
  `:dynamic_repo`, the Repo of the SQLite file of their Deploy home.
  """

  alias Conductor.Runtime.Deploy.Copy

  @doc "Runs every migration that has not run: `:ok`, or `{:error, why}` when one fails."
  @spec run() :: :ok | {:error, String.t()}
  def run do
    [repo] = Application.fetch_env!(:conductor, :ecto_repos)

    {source, opts} =
      Keyword.pop_lazy(Copy.config(:migrate), :migrations, fn ->
        Ecto.Migrator.migrations_path(repo)
      end)

    _versions = Ecto.Migrator.run(repo, source, :up, [all: true] ++ opts)
    :ok
  rescue
    e -> {:error, Exception.message(e)}
  end
end
