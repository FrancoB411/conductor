defmodule Conductor.Features.Conductor530Test do
  # dendral/conductor#530: the Contract Card of conductor#528. Conductor drops stops.engineer, stops.last_hook,
  # session_states.prompted_at and the table refusals, which no code of lib/ reads or writes since conductor#512 and
  # conductor#528 (guides/architecture/changing-code.md, "When Conductor Needs Two Cards"). Each scenario runs the real
  # migrations of priv/repo/migrations on a new SQLite file in a tmp folder, through a dynamic Repo, so the shared test
  # database keeps its schema.
  # conductor#761 adds a new table of the name refusals, which holds counts, in a later migration. So the scenarios of
  # the drop stop at the migration of this Card, and the old copy finds none of the old columns in the new table.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-530.feature"

  alias Conductor.Migrations
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.SessionState
  alias Conductor.Runtime.Storage.Stop

  @moduletag :tmp_dir

  # The newest migration that the four old forms need, and the migration of this Card that drops them.
  @made 20_261_217_225_814
  @dropped 20_261_219_030_658

  # The old forms as the old migrations made them: {name, type, not null}.
  @stops_columns [{"engineer", "TEXT", 0}, {"last_hook", "TEXT", 0}]
  @session_states_columns [{"prompted_at", "INTEGER", 0}]
  @refusals_columns [
    {"id", "INTEGER", 0},
    {"card", "TEXT", 1},
    {"commit", "TEXT", 1},
    {"tool", "TEXT", 1},
    {"command", "TEXT", 1},
    {"reason", "TEXT", 1},
    {"line", "TEXT", 1},
    {"refused_at", "INTEGER", 1},
    {"answered_at", "INTEGER", 0}
  ]

  setup_all do
    [migrations: Migrations.all()]
  end

  setup %{tmp_dir: tmp} do
    [repo: Migrations.start_repo(tmp)]
  end

  defp migrate(%{repo: repo, migrations: migrations}, direction, opts),
    do: Migrations.run(repo, migrations, direction, opts)

  defp names(%{repo: repo}, table),
    do: for({name, _, _} <- Migrations.columns(repo, table), do: name)

  defp old_forms?(%{repo: repo}) do
    Enum.all?(@stops_columns, &(&1 in Migrations.columns(repo, "stops"))) and
      Enum.all?(@session_states_columns, &(&1 in Migrations.columns(repo, "session_states"))) and
      Migrations.columns(repo, "refusals") == @refusals_columns
  end

  # Scenario: The database migrates

  defgiven ~r/^a database with the four old forms\z/, _, context do
    migrate(context, :up, to: @made)
    assert old_forms?(context)
  end

  defwhen ~r/^Conductor runs its migrations\z/, _, context do
    assert @dropped in migrate(context, :up, to: @dropped)
  end

  defthen ~r/^stops has no columns engineer and last_hook\z/, _, context do
    names = names(context, "stops")
    assert "card" in names
    refute "engineer" in names
    refute "last_hook" in names
  end

  defthen ~r/^session_states has no column prompted_at\z/, _, context do
    names = names(context, "session_states")
    assert "session" in names
    refute "prompted_at" in names
  end

  defthen ~r/^the database has no table refusals\z/, _, %{repo: repo} do
    refute Migrations.table?(repo, "refusals")
  end

  # Scenario: The migration rolls back

  defgiven ~r/^a database after the migration of this Card\z/, _, %{repo: repo} = context do
    migrate(context, :up, to: @dropped)
    refute Migrations.table?(repo, "refusals")
  end

  defwhen ~r/^Conductor rolls back the newest migration\z/, _, context do
    assert migrate(context, :down, to: @dropped) == [@dropped]
  end

  defthen ~r/^the two columns, the column and the table exist again with their old types and no rows\z/,
          _,
          %{repo: repo} = context do
    assert old_forms?(context)
    assert ["card", "commit", "command"] in Migrations.unique_indexes(repo, "refusals")
    assert Migrations.query!(repo, "select count(*) from refusals") == [[0]]

    assert Migrations.query!(
             repo,
             "select count(*) from stops where engineer is not null or last_hook is not null"
           ) == [[0]]

    assert Migrations.query!(
             repo,
             "select count(*) from session_states where prompted_at is not null"
           ) ==
             [[0]]
  end

  # Scenario: The old copy runs on the new schema

  defgiven ~r/^the code of card conductor#528 runs as the old copy\z/, _, _ do
    {:ok, %{files: Path.wildcard("lib/**/*.{ex,exs,heex}")}}
  end

  defwhen ~r/^the standby runs the migration of this Card\z/, _, context do
    migrate(context, :up, all: true)
    refute "refused_at" in names(context, "refusals")
  end

  defthen ~r/^the old copy keeps writing Stops and session states, because it reads and writes none of the four\z/,
          _,
          %{files: files, repo: repo} do
    assert length(files) > 100

    assert for(file <- files, File.read!(file) =~ ~r/last_hook|prompted_at|refused_at/, do: file) ==
             []

    refute :engineer in Stop.__schema__(:fields)

    Repo.put_dynamic_repo(repo)
    now = DateTime.truncate(DateTime.utc_now(), :second)
    Repo.insert!(%Stop{card: "conductor#530", cause: "test", began_at: now})
    Repo.insert!(%SessionState{session: "conductor#530", hook: "Stop", at: 1, seq: 1})
    assert [%Stop{card: "conductor#530"}] = Repo.all(Stop)
    assert [%SessionState{session: "conductor#530", jobs: 0}] = Repo.all(SessionState)
  end
end
