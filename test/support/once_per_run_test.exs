defmodule Conductor.OncePerRunTest do
  # The rule "One browser job runs the Storybook pictures once" (conductor#774): one `mix test` makes a shared result
  # once, each test file that needs the pictures or a stylesheet takes the shared one, and the files of the pictures
  # stand in one part of Conductor.E2eParts, which is one browser job.
  use ExUnit.Case, async: true

  alias Conductor.E2eParts
  alias Conductor.OncePerRun
  alias Conductor.StoryPictures

  @passed %{output: "  4 passed\n", status: 0, tests: 4}

  # Gives `result`, and tells the test about each run.
  defp counted(result) do
    test = self()

    fn ->
      send(test, :made)
      result
    end
  end

  defp made(count \\ 0) do
    receive do
      :made -> made(count + 1)
    after
      0 -> count
    end
  end

  test "Many: each later caller gets the result of the first run, with no second run" do
    take = counted(@passed)
    assert for(_file <- 1..3, do: StoryPictures.run(take)) == [@passed, @passed, @passed]
    assert made() == 1
  end

  test "Many: callers at the same time wait for the one run" do
    make = counted(:made_once)

    results =
      1..5
      |> Task.async_stream(fn _caller -> OncePerRun.get(make, make) end, timeout: :infinity)
      |> Enum.map(fn {:ok, result} -> result end)

    assert results == List.duplicate(:made_once, 5)
    assert made() == 1
  end

  test "Zero: a result of nil or false counts as made" do
    for result <- [nil, false] do
      make = counted(result)
      assert [OncePerRun.get(make, make), OncePerRun.get(make, make)] == [result, result]
      assert made() == 1
    end
  end

  test "Exceptions: a failed run is the result of each caller" do
    take = counted(%{@passed | output: "story-icon-1440.png: 12 pixels differ", status: 1})

    for _file <- 1..3 do
      assert_raise ExUnit.AssertionError, ~r/story-icon-1440\.png: 12 pixels differ/, fn ->
        StoryPictures.assert_passed(StoryPictures.run(take))
      end
    end

    assert made() == 1
  end

  test "Exceptions: a run that raises keeps no result" do
    key = make_ref()
    assert_raise RuntimeError, fn -> OncePerRun.get(key, fn -> raise "no browser" end) end
    assert OncePerRun.get(key, fn -> :made end) == :made
  end

  test "Boundaries: a run of fewer or more pictures than the story pages does not pass" do
    for count <- ["3", "14", "40"] do
      assert_raise ExUnit.AssertionError, fn ->
        StoryPictures.assert_passed(%{@passed | output: "  #{count} passed\n"})
      end
    end
  end

  test "the test files of the Storybook pictures stand in one part, so one browser job runs them" do
    files = StoryPictures.test_files()
    assert length(files) >= 3
    parts = for number <- E2eParts.numbers(), files -- E2eParts.files(number) != files, do: number

    assert [_one] = parts,
           "the parts #{inspect(parts)} each run the Storybook pictures: #{inspect(files)}"
  end

  test "no test file runs all the Storybook pictures itself, saves the story pages itself, or builds an asset itself" do
    # The other scripts of test/, such as test/visual/stories.exs, run by hand and not in a browser job.
    files = E2eParts.all_test_files() ++ Path.wildcard("test/support/**/*.ex")
    sources = files -- [Path.relative_to_cwd(__ENV__.file)]

    for file <- sources, text = File.read!(file) do
      refute text =~ ~r/Mix\.Task\.(re)?run\(\s*"(tailwind|esbuild)"/,
             "#{file} builds an asset itself: call Conductor.BrowserAssets"

      if file != "test/support/story_pictures.ex",
        do:
          refute(
            text =~ "StoryPages.save(",
            "#{file} saves the story pages: call StoryPictures.pages/0"
          )

      # A run of one story page, with --grep, is no run of all the pictures (conductor#406).
      if file != "test/support/story_pictures.ex" and text =~ ~s("stories.spec.mjs"),
        do:
          assert(text =~ ~s("--grep"), "#{file} runs all the pictures: call StoryPictures.run/1")
    end
  end
end
