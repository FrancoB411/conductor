defmodule Conductor.Architecture.GuidesNameExistingChecksTest do
  @moduledoc """
  Each guide line that names a check file names a file that exists (conductor#260). The test reads each guide of
  `guides/` with `Conductor.GuideChecks`, and its message names the guide, the line, the file and the two ways out.

  The Card planned a warning first for the gaps on master. The first test below found 0 gaps on master, so it fails
  at once: only the pull request that makes a gap fails, and no Card that does not touch a guide or a check.
  """

  use ExUnit.Case, async: true

  alias Conductor.GuideChecks

  @moduletag :tmp_dir

  test "each check file that a guide names exists" do
    assert GuideChecks.gaps(Path.wildcard("guides/**/*.md")) == []
  end

  test "a guide that names a missing check file gives the guide, the line, the file and the two ways out",
       %{tmp_dir: dir} do
    guide = Path.join(dir, "guide.md")

    File.write!(guide, """
    # A guide

    A test keeps the rule (`test/architecture/no_such_check_test.exs`).
    A test keeps this rule too (`test/architecture/guides_name_existing_checks_test.exs`).
    No test can see it, checked by review: `test/architecture/no_such_check_test.exs` cannot read a screen.
    """)

    assert [gap] = GuideChecks.gaps([guide])
    assert gap =~ "#{guide}:3"
    assert gap =~ "`test/architecture/no_such_check_test.exs`"
    assert gap =~ "add the check"
    assert gap =~ "`checked by review:`"
  end
end
