defmodule Conductor.Architecture.StopsChangeNothingTest do
  @moduledoc """
  A Stop changes nothing on its Card (conductor#53, scenario 5): the Rules and the StateKeeper's helper that writes the
  Stops name no EventBus, no Command and no Adapter, so no change of a Stop can publish an Event or run a Command. The
  scenario tests one run; this test holds for every run.
  """

  use ExUnit.Case, async: true

  @files [
    "lib/conductor/core/stops.ex",
    "lib/conductor/runtime/state_keeper/stop_recorder.ex",
    "lib/conductor/runtime/state_keeper/stop_table.ex"
  ]

  @forbidden ~w(EventBus Commands CommandPicker Adapters ObanUniqueJob)a

  test "the Stop modules name no EventBus, Command or Adapter" do
    for file <- @files do
      assert names(file) -- @forbidden == names(file),
             "#{file} names a module that changes the outside world"
    end
  end

  # Each part of each module name in the code of `file`; comments and docs do not count.
  defp names(file) do
    {_ast, names} =
      file
      |> File.read!()
      |> Code.string_to_quoted!()
      |> Macro.prewalk([], fn
        {:__aliases__, _meta, parts} = node, names -> {node, parts ++ names}
        node, names -> {node, names}
      end)

    Enum.uniq(names)
  end
end
