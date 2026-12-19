defmodule Conductor.Migrations do
  @moduledoc """
  The migrations of `priv/repo/migrations` as the tests read them (conductor#79, conductor#488): each file with its
  version and its module.

  `Code.require_file/1` compiles a file only when no test required it before, and then returns nil. So each test that
  needs a migration module comes here: the first test compiles the file, and each later test loads the same module.
  """

  alias Conductor.Runtime.Storage.Repo
  alias Ecto.Migrator

  @doc "Each migration of the Repo, oldest first, as `{version, module}`."
  @spec all() :: [{integer(), module()}]
  def all do
    for file <- Enum.sort(files()) do
      {version, "_" <> _name} = Integer.parse(Path.basename(file))
      {version, load(file)}
    end
  end

  @doc "The module of the one migration whose file name ends in `name`."
  @spec named(String.t()) :: module()
  def named(name) do
    [file] = Enum.filter(files(), &String.ends_with?(&1, "_#{name}.exs"))
    load(file)
  end

  @doc "The version of the newest migration file."
  @spec newest() :: integer()
  def newest do
    files()
    |> Enum.map(&elem(Integer.parse(Path.basename(&1)), 0))
    |> Enum.max()
  end

  @doc """
  Starts a Repo on a new SQLite file in `dir`, under the supervisor of the test that calls it, and returns its pid. A
  test runs the migrations on it through `run/4`, so the shared test database keeps its schema (conductor#488).
  """
  @spec start_repo(Path.t()) :: pid()
  def start_repo(dir) do
    ExUnit.Callbacks.start_supervised!(
      {Repo,
       name: nil,
       database: Path.join(dir, "conductor.db"),
       pool: DBConnection.ConnectionPool,
       pool_size: 1}
    )
  end

  @doc "Runs `migrations` in `direction` on the Repo `repo` of `start_repo/1`, and returns the versions that it ran."
  @spec run(pid(), [{integer(), module()}], :up | :down, keyword()) :: [integer()]
  def run(repo, migrations, direction, opts),
    do: Migrator.run(Repo, migrations, direction, [dynamic_repo: repo, log: false] ++ opts)

  @doc "The rows of `sql` on the Repo `repo` of `start_repo/1`."
  @spec query!(pid(), String.t()) :: [list()]
  def query!(repo, sql) do
    Ecto.Adapters.SQL.query!(repo, sql).rows
  end

  @doc "Whether the database of `repo` holds the table `table`."
  @spec table?(pid(), String.t()) :: boolean()
  def table?(repo, table),
    do:
      query!(repo, "select name from sqlite_master where type = 'table' and name = '#{table}'") !=
        []

  @doc "The columns of `table`, in order, each as `{name, type, not null}`."
  @spec columns(pid(), String.t()) :: [{String.t(), String.t(), 0 | 1}]
  def columns(repo, table) do
    for [_cid, name, type, notnull, _default, _pk] <- query!(repo, "pragma table_info(#{table})"),
        do: {name, type, notnull}
  end

  @doc "The unique indexes of `table`, each as the list of its columns."
  @spec unique_indexes(pid(), String.t()) :: [[String.t()]]
  def unique_indexes(repo, table) do
    for [_seq, name, 1 = _unique, _origin, _partial] <-
          query!(repo, "pragma index_list(#{table})"),
        do: for([_seqno, _cid, column] <- query!(repo, "pragma index_info(#{name})"), do: column)
  end

  defp files, do: Path.wildcard(Path.join(Migrator.migrations_path(Repo), "*.exs"))

  defp load(file) do
    [_line, name] = Regex.run(~r/^defmodule ([\w.]+) do/m, File.read!(file))
    Code.require_file(file)
    Code.ensure_loaded!(Module.concat([name]))
  end
end
