defmodule Conductor.Commands.CloseEpicTest do
  @moduledoc """
  CloseEpic closes the open milestone of an Epic with one comment on the merged Card that names the merge
  (dendral/conductor#201, dendral/conductor#425; lib/conductor/commands/close_epic.ex).
  """

  # Not async: the test GitHost is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.CloseEpic
  alias Conductor.Scope

  setup do
    start_supervised!(Fake)
    Fake.add_card("conductor#7")
    Fake.add_milestone("conductor", 3, "```gherkin\nFeature: F\n```\n", ["conductor#7"])
    :ok
  end

  defp run(scope \\ Scope.system()),
    do: CloseEpic.run(scope, %{card: "conductor#7", epic: "conductor#m3", head: "c0ffee1"})

  defp state, do: elem(GitHost.milestone("conductor", "3"), 1).state

  test "closes the open milestone with one comment on the Card that names the merged commit" do
    assert run() == :ok
    assert state() == "closed"
    assert {:ok, [comment]} = Fake.comments("conductor#7")
    assert comment =~ "c0ffee1"
    assert comment =~ "/conductor/milestone/3"
  end

  test "a run again after a failed close writes no second comment" do
    Fake.add_comment(
      "conductor#7",
      "Closes. <!-- epic-closed epic=conductor#m3 commit=c0ffee1 -->"
    )

    assert run() == :ok
    assert state() == "closed"
    assert {:ok, [_one]} = Fake.comments("conductor#7")
  end

  test "a milestone that is closed already gets nothing" do
    GitHost.close_milestone("conductor", 3)
    assert run() == :ok
    assert Fake.comments("conductor#7") == {:ok, []}
  end

  test "an Engineer may not close an Epic" do
    assert {:error, _denied} = run(Scope.for_engineer("conductor#7"))
    assert state() == "open"
    assert Fake.comments("conductor#7") == {:ok, []}
  end

  test "the Owner may close an Epic" do
    assert run(Scope.for_account("dendral-owner", :owner)) == :ok
    assert state() == "closed"
  end
end
