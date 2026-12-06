defmodule Conductor.Commands.CloseEpicTest do
  @moduledoc """
  CloseEpic closes an open Epic with one comment that names the merge (dendral/conductor#201;
  lib/conductor/commands/close_epic.ex).
  """

  # Not async: the test GitHost is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.CloseEpic
  alias Conductor.Scope

  setup do
    start_supervised!(Fake)
    Fake.add_card("conductor#300")
    :ok
  end

  defp run(scope \\ Scope.system()),
    do: CloseEpic.run(scope, %{card: "conductor#7", epic: "conductor#300", head: "c0ffee1"})

  defp state, do: elem(Fake.card("conductor#300"), 1).state

  test "closes the open Epic with one comment that names the Card and the merged commit" do
    assert run() == :ok
    assert state() == "closed"
    assert {:ok, [comment]} = Fake.comments("conductor#300")
    assert comment =~ "conductor#7"
    assert comment =~ "c0ffee1"
  end

  test "a run again after a failed close writes no second comment" do
    Fake.add_comment(
      "conductor#300",
      "Closes. <!-- epic-closed card=conductor#7 commit=c0ffee1 -->"
    )

    assert run() == :ok
    assert state() == "closed"
    assert {:ok, [_one]} = Fake.comments("conductor#300")
  end

  test "an Epic that is closed already gets nothing" do
    Fake.close("conductor#300")
    assert run() == :ok
    assert Fake.comments("conductor#300") == {:ok, []}
  end

  test "an Engineer may not close an Epic" do
    assert {:error, _denied} = run(Scope.for_engineer("conductor#7"))
    assert state() == "open"
  end
end
