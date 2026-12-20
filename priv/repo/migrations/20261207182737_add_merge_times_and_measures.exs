defmodule Conductor.Repo.Migrations.AddMergeTimesAndMeasures do
  use Ecto.Migration

  # The merge history of the Cards (dendral/conductor#94): the move into Build, the green CI and the merge of each pull
  # request, as the StateKeeper records them at its Clock Facts, and whether a Deploy of the merge failed. The merge time
  # budget and the Performance measures read it. And the saved Performance measures: one row for each measure of each
  # day and each week. Expand only (ADR 0028, item 11): the old code reads neither table, so a RollBack works on the
  # new schema.
  #
  # No module of lib/ owns `merge_times` since conductor#537: the merge budget reads each time from Gitea. So this
  # migration declares the table (guides/architecture/capacity.md).
  #
  # **Bound:** about 210 rows, under 100 KB, as the last StateKeeper that wrote the table left it. No code reads or
  # writes it, so it grows no more.
  #
  # **Remover:** the Contract Card conductor#615 drops the table once no running copy of Conductor reads it
  # (guides/architecture/changing-code.md, "When Conductor Needs Two Cards").
  def change do
    create table(:merge_times) do
      add :card, :string, null: false
      add :title, :text
      add :reversible, :boolean, null: false, default: true
      add :build_at, :utc_datetime, null: false
      add :green_at, :utc_datetime
      add :merged_at, :utc_datetime
      add :deploy_failed, :boolean, null: false, default: false
    end

    # One open row for each Card at most: the row of its pull request that is not merged yet.
    create unique_index(:merge_times, [:card],
             where: "merged_at IS NULL",
             name: :merge_times_open_card
           )

    create index(:merge_times, [:merged_at])

    create table(:measures) do
      add :period, :string, null: false
      add :from, :utc_datetime, null: false
      add :name, :string, null: false
      add :value, :map
      add :goal, :string, null: false
      add :target, :integer
      add :saved_at, :utc_datetime, null: false
    end

    create unique_index(:measures, [:period, :name])
    create index(:measures, [:from])
  end
end
