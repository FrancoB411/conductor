defmodule Conductor.Repo.Migrations.DropMergeTimes do
  use Ecto.Migration

  # The Contract Card of conductor#537 (guides/architecture/changing-code.md, "When Conductor Needs Two Cards"): no code
  # of lib/ reads or writes the table merge_times since conductor#537, because the merge budget reads each green and
  # merge time from Gitea. So the old copy and a RollBack work on a schema without it (ADR 0028, item 11). `down` makes
  # the table again as 20261207182737_add_merge_times_and_measures.exs made it, with no rows.
  def up do
    drop index(:merge_times, [:merged_at])
    drop index(:merge_times, [:card], name: :merge_times_open_card)
    drop table(:merge_times)
  end

  def down do
    create table(:merge_times) do
      add :card, :string, null: false
      add :title, :text
      add :reversible, :boolean, null: false, default: true
      add :build_at, :utc_datetime, null: false
      add :green_at, :utc_datetime
      add :merged_at, :utc_datetime
      add :deploy_failed, :boolean, null: false, default: false
    end

    create unique_index(:merge_times, [:card],
             where: "merged_at IS NULL",
             name: :merge_times_open_card
           )

    create index(:merge_times, [:merged_at])
  end
end
