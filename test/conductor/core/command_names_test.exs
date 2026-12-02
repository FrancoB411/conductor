defmodule Conductor.Core.CommandNamesTest do
  @moduledoc "The one list of Command names (conductor#64)."

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandNames

  # Unit: the CommandPicker calls name!/1 when it compiles, so a name that the list lacks fails the build.
  test "name!/1 gives a name of the list, and raises on any other" do
    assert CommandNames.name!(:move_card) == :move_card
    assert_raise FunctionClauseError, fn -> CommandNames.name!(:no_such_command) end
  end
end
