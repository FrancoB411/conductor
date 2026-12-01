defmodule Conductor.Commands.MoveCardTest do
  @moduledoc "MoveCard moves a Card through the GitHost Adapter (lib/conductor/commands/move_card.ex)."

  # Not async: the test GitHost is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Commands.MoveCard
  alias Conductor.FakeGitHost
  alias Conductor.Scope

  setup do
    start_supervised!(FakeGitHost)
    FakeGitHost.add_card("conductor#7")
    :ok
  end

  test "the system Scope moves the Card into the column" do
    assert MoveCard.run(Scope.system(), %{card: "conductor#7", column: "Review"}) == :ok
    assert FakeGitHost.column("conductor#7") == {:ok, "Review"}
  end

  test "an Engineer's Scope may not move a Card" do
    engineer = %Scope{account: "engineer-1", role: :engineer}

    assert MoveCard.run(engineer, %{card: "conductor#7", column: "Done"}) ==
             {:error, :unauthorized}

    assert FakeGitHost.column("conductor#7") == {:ok, "Draft"}
  end
end
