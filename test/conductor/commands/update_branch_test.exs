defmodule Conductor.Commands.UpdateBranchTest do
  @moduledoc """
  The UpdateBranch Command stops for a Card with no pull request, and succeeds for a merged one
  (lib/conductor/commands/update_branch.ex, conductor#307). test/features/conductor_49_test.exs covers the update of
  a branch behind master and its conflict.
  """

  # Not async: the test GitHost is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.UpdateBranch
  alias Conductor.Scope

  @args %{card: "conductor#7", head: "c0ffee1"}

  setup do
    start_supervised!(Fake)
    Fake.add_card("conductor#7")
    :ok
  end

  test "a Card with no pull request stops the Command" do
    assert UpdateBranch.run(Scope.system(), @args) ==
             {:cancel, {:no_pull_request, "conductor#7"}}
  end

  test "a merged pull request needs no update, so the Command succeeds" do
    Fake.open_pull_request("conductor#7", "c0ffee1")
    Fake.owner_merges("conductor#7")
    assert UpdateBranch.run(Scope.system(), @args) == :ok
  end
end
