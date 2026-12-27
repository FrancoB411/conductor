defmodule Conductor.Core.Helpers.ProseTest do
  # conductor#786: the split of a text into prose and code, which each check of the prose shares.
  use ExUnit.Case, async: true

  doctest Conductor.Core.Helpers.Prose
end
