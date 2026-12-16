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

  defp files, do: Path.wildcard(Path.join(Migrator.migrations_path(Repo), "*.exs"))

  defp load(file) do
    [_line, name] = Regex.run(~r/^defmodule ([\w.]+) do/m, File.read!(file))
    Code.require_file(file)
    Code.ensure_loaded!(Module.concat([name]))
  end
end
