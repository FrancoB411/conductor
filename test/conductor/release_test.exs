defmodule Conductor.ReleaseTest do
  # The test Repo holds every migration already, so each call finds no work and leaves the schema as it is.
  use Conductor.DataCase, async: false

  alias Conductor.Release
  alias Conductor.Runtime.Storage.Repo

  test "migrate runs the migrations of each repo, and finds none pending on the test Repo" do
    assert [{:ok, [], _apps}] = Release.migrate()
  end

  test "rollback to a version above the newest migration rolls back no migration" do
    assert {:ok, [], _apps} = Release.rollback(Repo, 99_991_231_235_959)
  end
end
