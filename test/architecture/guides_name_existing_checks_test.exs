defmodule Conductor.Architecture.GuidesNameExistingChecksTest do
  @moduledoc """
  Each guide line that names a check file names a file that exists (conductor#260). The test reads each guide of
  `guides/` with `Conductor.GuideChecks`. Master holds no such gap, so the test fails only the pull request that makes
  one, and its message names the guide, the line, the file and the two ways out.
  """

  use ExUnit.Case, async: true

  alias Conductor.GuideChecks

  test "each check file that a guide names exists" do
    assert GuideChecks.gaps(Path.wildcard("guides/**/*.md")) == []
  end
end
