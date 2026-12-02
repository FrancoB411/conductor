defmodule Conductor.Core.CommandNamesTest do
  @moduledoc "The one list of Command names (conductor#64)."

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandNames

  # Unit: the CommandPicker calls name!/1 when it compiles, so a name that the list lacks fails the build.
  # The type checker already refuses a call with any other name.
  test "name!/1 gives a name of the list" do
    for name <- CommandNames.all(), do: assert(CommandNames.name!(name) == name)
  end
end
