defmodule Conductor.Repo.Migrations.AddRefusals do
  use Ecto.Migration

  # Each refusal by the AI Coding Tool's own guard of a call that a Card names (dendral/conductor#222): the refused
  # call, the reason of the guard, the Card's line, the commit of the Card's pull request ("" before it has one), the
  # time of the refusal, and the time of the prompt that answered it. The StateKeeper alone writes it. A table of its
  # own, not a key of `card_states`: a RollBack starts the old code on the database, and the old code cannot read a key
  # of `card_states` that it does not know. The unique index keeps one row for one call on one commit of a Card, so the
  # same refusal twice gives one Wait. Times are Unix seconds.
  #
  # No module of lib/ owns `refusals` since conductor#512: the Engineer's state holds the refusal that the Engineer is
  # stuck on, so this migration declares the table (guides/architecture/capacity.md).
  #
  # **Bound:** the rows of the open Cards as the last StateKeeper that wrote the table left them, a few KB each. No code
  # reads or writes it, so it grows no more.
  #
  # **Remover:** a Contract Card drops the table once no running copy of Conductor reads it
  # (guides/architecture/changing-code.md, "When Conductor Needs Two Cards").
  #
  # **Home:** Gitea holds each Card, so `card_states` is a copy. Card conductor#546 deletes it
  # (docs/decisions/20261221001814-each-table-names-its-home.md).
  def change do
    create table(:refusals) do
      add :card, :string, null: false
      add :commit, :string, null: false
      add :tool, :string, null: false
      add :command, :text, null: false
      add :reason, :text, null: false
      add :line, :text, null: false
      add :refused_at, :integer, null: false
      add :answered_at, :integer
    end

    create unique_index(:refusals, [:card, :commit, :command])
  end
end
