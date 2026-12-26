defmodule Conductor.E2ePartsTest do
  # conductor#771: the split of the browser test files by their measured times, and the check of a missing time.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.E2eParts

  # A table of times, and groups of its files: each file is in at most one group.
  defp tables do
    gen all(
          seconds <- map_of(string(?a..?z, min_length: 1, max_length: 3), integer(0..200)),
          sizes <- list_of(integer(2..4), max_length: 3)
        ) do
      {groups, _alone} = Enum.map_reduce(sizes, Map.keys(seconds), &Enum.split(&2, &1))
      {seconds, groups}
    end
  end

  property "each file is in exactly one part, and the parts differ by at most the longest file or group" do
    check all({seconds, groups} <- tables()) do
      files = Enum.sort(Map.keys(seconds))
      [one, two] = parts = E2eParts.split(files, seconds, groups)

      assert Enum.sort(one ++ two) == files

      for group <- groups, do: assert(Enum.any?(parts, &(group -- &1 == [])))

      longest =
        (groups ++ Enum.map(files, &[&1]))
        |> Enum.map(&E2eParts.time(&1, seconds))
        |> Enum.max(fn -> 0 end)

      assert abs(E2eParts.time(one, seconds) - E2eParts.time(two, seconds)) <= longest
    end
  end

  property "the same times give the same parts, in any order of the files" do
    check all({seconds, groups} <- tables(), files <- constant(Map.keys(seconds))) do
      assert E2eParts.split(files, seconds, groups) ==
               E2eParts.split(Enum.reverse(files), seconds, groups)
    end
  end

  test "zero: no file gives two empty parts" do
    assert E2eParts.split([], %{}) == [[], []]
  end

  test "a file with no time still runs in one part, and its time counts as 0" do
    assert E2eParts.split(["a", "b", "new"], %{"a" => 9, "b" => 5}) == [["a"], ["b", "new"]]
  end

  test "a group with a file that is gone keeps the files that are left" do
    assert E2eParts.split(["a", "b"], %{"a" => 1, "b" => 1}, [["a", "b", "gone"]]) == [
             ["a", "b"],
             []
           ]
  end

  test "the check names a file with no time, and a time with no e2e test file" do
    assert E2eParts.check(["a"], %{"a" => 1}) == :ok
    assert {:error, missing} = E2eParts.check(["a", "b"], %{"a" => 1})
    assert missing =~ "b has no measured time"
    assert {:error, gone} = E2eParts.check([], %{"a" => 1})
    assert gone =~ "a has a measured time, but holds no e2e test"
  end

  test "a file with the tag on one test, on the module or on one scenario holds an e2e test; a plain file does not" do
    assert E2eParts.e2e?("test/features/conductor_708_test.exs")
    assert E2eParts.e2e?("test/conductor_web/storybook_visual_test.exs")
    assert E2eParts.e2e?("test/features/conductor_698_test.exs")
    refute E2eParts.e2e?("test/features/conductor_438_test.exs")
  end
end
