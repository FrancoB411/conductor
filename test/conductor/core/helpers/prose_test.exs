defmodule Conductor.Core.Helpers.ProseTest do
  # conductor#786: the split of a text into prose and code, which each check of the prose shares.
  use ExUnit.Case, async: true

  alias Conductor.Core.Helpers.Prose

  doctest Prose

  test "zero: an empty text has no prose and no code" do
    assert Prose.split("") == {"", []}
  end

  test "boundary: each line after a fence with no end is code" do
    assert Prose.split("Run:\n```\nmix test\nDone.") == {"Run:\n\n\n", ["mix test", "Done."]}
  end
end
