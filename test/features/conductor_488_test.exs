defmodule Conductor.Features.Conductor488Test do
  # dendral/conductor#488: the Contract Card of conductor#487. Conductor drops the table burn_downs, which no code of
  # lib/ reads or writes since conductor#487 (guides/architecture/changing-code.md, "When Conductor Needs Two Cards").
  # Each scenario runs the real migrations of priv/repo/migrations on a new SQLite file in a tmp folder, through a
  # dynamic Repo, so the shared test database keeps its schema.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-488.feature"

  alias Conductor.Runtime.Storage.Repo
  alias Ecto.Migrator

  @moduletag :tmp_dir

  # The migration that made the table, and the migration of this Card that drops it.
  @made 20_261_208_000_425
  @dropped 20_261_216_155_922

  # The columns of burn_downs as the migration @made made them: {name, type, not null}.
  @old_columns [
    {"id", "INTEGER", 0},
    {"day", "TEXT", 1},
    {"total", "INTEGER", 1},
    {"closed", "INTEGER", 1},
    {"open", "INTEGER", 1},
    {"saved_at", "TEXT", 1}
  ]

  # Each migration as {version, module}. `Code.require_file/1` compiles a file only when no test required it before,
  # as the test of conductor#79 does, so no test defines a migration module again.
  setup_all do
    migrations =
      for file <- Path.wildcard(Path.join(Migrator.migrations_path(Repo), "*.exs")) do
        {version, "_" <> _name} = Integer.parse(Path.basename(file))
        [_line, name] = Regex.run(~r/^defmodule ([\w.]+) do/m, File.read!(file))
        Code.require_file(file)
        {version, Code.ensure_loaded!(Module.concat([name]))}
      end

    [migrations: migrations]
  end

  setup %{tmp_dir: tmp} do
    repo =
      start_supervised!(
        {Repo,
         name: nil,
         database: Path.join(tmp, "conductor.db"),
         pool: DBConnection.ConnectionPool,
         pool_size: 1}
      )

    [repo: repo]
  end

  defp migrate(%{repo: repo, migrations: migrations}, direction, opts),
    do: Migrator.run(Repo, migrations, direction, [dynamic_repo: repo, log: false] ++ opts)

  defp query!(%{repo: repo}, sql) do
    Repo.put_dynamic_repo(repo)
    %{rows: rows} = Repo.query!(sql)
    rows
  end

  defp table?(context),
    do:
      query!(
        context,
        "select name from sqlite_master where type = 'table' and name = 'burn_downs'"
      ) !=
        []

  defp columns(context) do
    for [_cid, name, type, notnull, _default, _pk] <-
          query!(context, "pragma table_info(burn_downs)"),
        do: {name, type, notnull}
  end

  # The unique indexes of burn_downs, each as the list of its columns.
  defp unique_indexes(context) do
    for [_seq, name, 1 = _unique, _origin, _partial] <-
          query!(context, "pragma index_list(burn_downs)"),
        do:
          for([_seqno, _cid, column] <- query!(context, "pragma index_info(#{name})"), do: column)
  end

  # Scenario: The database migrates

  defgiven ~r/^a database with the table burn_downs\z/, _, context do
    migrate(context, :up, to: @made)
    assert table?(context)
  end

  defwhen ~r/^Conductor runs its migrations\z/, _, context do
    assert @dropped in migrate(context, :up, all: true)
  end

  defthen ~r/^the database has no table burn_downs\z/, _, context do
    refute table?(context)
  end

  # Scenario: The migration rolls back

  defgiven ~r/^a database without the table burn_downs\z/, _, context do
    migrate(context, :up, all: true)
    refute table?(context)
  end

  defwhen ~r/^Conductor rolls back the newest migration\z/, _, context do
    assert migrate(context, :down, to: @dropped) == [@dropped]
  end

  defthen ~r/^the database has the table burn_downs with its old columns\z/, _, context do
    assert columns(context) == @old_columns
    assert ["day"] in unique_indexes(context)
  end

  # Scenario: The old copy runs on the new schema

  defgiven ~r/^the code of card 487 runs as the old copy\z/, _, _ do
    {:ok, %{files: Path.wildcard("lib/**/*.{ex,exs,heex}")}}
  end

  defwhen ~r/^the standby runs the migration that drops burn_downs\z/, _, context do
    migrate(context, :up, all: true)
    refute table?(context)
  end

  defthen ~r/^the old copy keeps working, because it reads and writes no table burn_downs\z/,
          _,
          %{files: files} do
    assert length(files) > 100
    assert for(file <- files, File.read!(file) =~ "burn_downs", do: file) == []
  end
end
