defmodule Conductor.Features.Conductor546Test do
  # dendral/conductor#546 is the Contract Card of conductor#545. A migration drops the table card_states. Since
  # conductor#545, no code of lib/ reads or writes the table. The Sensors read each Card from Gitea after a start
  # (guides/architecture/changing-code.md, "When Conductor Needs Two Cards").
  # The first scenario runs the real migrations on a new SQLite file in a tmp folder, through a dynamic Repo, as
  # conductor_615_test.exs does. Then it restarts the StateKeeper on the shared test database, which holds every
  # migration. The Board Sensor reads the Card from the in-memory test GitHost.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-546.feature"

  import Conductor.MergeBudgetSteps, only: [restart: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.ContractCardSteps
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Migrations
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.ShortcutTags

  @moduletag :tmp_dir

  # The migration of this Card, which drops the table.
  @dropped 20_261_221_001_453

  # The id of the shortcut tag of conductor#545 that marked the table.
  @tag_id "sc-28b9b518"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    [repo: Migrations.start_repo(tags.tmp_dir), migrations: Migrations.all()]
  end

  defp migrate(%{repo: repo, migrations: migrations}, direction, opts),
    do: Migrations.run(repo, migrations, direction, opts)

  # Scenario: The migration drops the table

  defgiven ~r/^a database with the card_states table and the Expand Card's code\z/,
           _,
           %{repo: repo} = context do
    # The test runs each migration before this Card, so the old migration that made the table runs before the drop.
    # Then it saves one row, as the StateKeeper before conductor#545 wrote it.
    migrate(context, :up, to: @dropped - 1)
    assert Migrations.table?(repo, "card_states")

    Migrations.query!(
      repo,
      "insert into card_states (card, facts, updated_at) " <>
        "values ('conductor#1', '{\"column\":\"Review\"}', '2026-12-18T10:00:00Z')"
    )

    # The code of conductor#545 has no schema of the table, and reads no row of it.
    assert for(
             file <- Path.wildcard("lib/**/*.{ex,exs,heex}"),
             File.read!(file) =~ ~r/\bCardState\b|from\(\w+ in "card_states"/,
             do: file
           ) == []

    :ok
  end

  defwhen ~r/^the standby runs the migrations\z/, _, context do
    assert @dropped in migrate(context, :up, all: true)
    :ok
  end

  defthen ~r/^the database has no card_states table, and Conductor starts and reads each Card from Gitea\z/,
          _,
          %{repo: repo} do
    refute Migrations.table?(repo, "card_states")

    # The shared test database holds every migration too, so it has no table either.
    assert Repo.query!("select name from sqlite_master where name = 'card_states'").rows == []

    # Conductor starts with no Card, and the Board Sensor reads the Card from Gitea.
    card = "conductor##{System.unique_integer([:positive])}"
    :ok = Fake.add(card, "Review")
    restart()
    assert StateKeeper.column(card) == :unknown

    :ok = Board.read_all()
    assert StateKeeper.column(card) == "Review"
    :ok
  end

  # Scenario: The shortcut is gone

  defgiven ~r/^the merge of this Card\z/, _, _ do
    {:ok, %{files: ContractCardSteps.files()}}
  end

  defwhen ~r/^the NoShortcuts Check searches the repo for sc-28b9b518\z/, _, %{files: files} do
    # The FindShortcuts Command of the NoShortcuts Check reads the tags of the files by `ShortcutTags.tags_in/1`.
    {:ok, %{tags: ShortcutTags.tags_in(files)}}
  end

  defthen ~r/^it finds no tag\z/, _, %{tags: tags} do
    ContractCardSteps.assert_gone(tags, @tag_id, "conductor#546")
  end
end
