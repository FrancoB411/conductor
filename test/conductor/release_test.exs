defmodule Conductor.ReleaseTest do
  # The test Repo holds every migration already, so each call finds no work and leaves the schema as it is.
  use Conductor.DataCase, async: false

  alias Conductor.Migrations
  alias Conductor.Release
  alias Conductor.Runtime.Storage.Repo
  alias Ecto.Migrator

  test "migrate runs the migrations of each repo, and finds none pending on the test Repo" do
    assert [{:ok, [], _apps}] = Release.migrate()
  end

  # conductor#488: a new migration, such as the one that drops burn_downs, is one the test Repo has run.
  test "the test Repo holds each migration of priv/repo/migrations, the newest too" do
    migrated = Migrator.migrated_versions(Repo)

    assert Migrations.newest() in migrated
    assert for({version, _module} <- Migrations.all(), version not in migrated, do: version) == []
  end

  # The version comes from the newest migration file, so a new migration moves it and no test edit is needed.
  test "rollback to a version above the newest migration rolls back no migration" do
    assert {:ok, [], _apps} = Release.rollback(Repo, Migrations.newest() + 1)
  end
end
