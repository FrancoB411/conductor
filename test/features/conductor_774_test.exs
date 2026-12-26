defmodule Conductor.Features.Conductor774Test do
  # dendral/conductor#774: a browser job makes each shared result once. Scenario 1 counts the runs with a stand-in for
  # the browser. The other scenarios are tagged e2e (`mix test --only e2e`, the job e2e of CI): scenario 2 compares one
  # real story page with a wrong baseline, and scenarios 3 and 4 run one real test of test/visual/landing.spec.mjs each.
  # The unit test is test/support/once_per_run_test.exs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: scenario 2 saves the story pages.
  use Cabbage.Feature, async: false, file: "conductor-774.feature"

  import Conductor.LandingBrowser, only: [assert_passed: 3]

  alias Conductor.E2eParts
  alias Conductor.LandingBrowser
  alias Conductor.StoryPictures

  @moduletag :tmp_dir
  # A tuple, not `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  @baselines Path.expand("../visual/baselines", __DIR__)
  @link "Learn more leads to the promise"
  @motion "the motion stops under reduced motion"

  # Scenario: Three test files need the Storybook pictures

  defgiven ~r/^three test files that check the Storybook pictures\z/, _, _ do
    files = StoryPictures.test_files()

    for file <-
          ~w(test/conductor_web/storybook_visual_test.exs test/features/conductor_182_test.exs
                   test/features/conductor_203_test.exs),
        do: assert(file in files, "#{file} does not ask for the Storybook pictures")

    {:ok, %{files: files}}
  end

  defwhen ~r/^one browser job runs all three\z/, _, %{files: files} do
    assert Enum.any?(E2eParts.numbers(), &(files -- E2eParts.files(&1) == []))
    {:ok, %{passed: run_all(files, 0), failed: run_all(files, 1)}}
  end

  defthen ~r/^the Storybook pictures run once in that job\z/, _, %{passed: passed} do
    assert passed.runs == 1
  end

  defthen ~r/^each of the three files passes only when that one run passed\z/, _, state do
    assert Enum.uniq(state.passed.results) == [:passed]
    assert state.failed.runs == 1
    assert Enum.all?(state.failed.results, &match?({:failed, _log}, &1))
  end

  # Scenario: A story picture changes

  # The icon's baseline is the picture of another page.
  defgiven ~r/^one story page that no longer matches its baseline\z/, _, %{tmp_dir: tmp} do
    for width <- [1440, 390] do
      File.cp!(
        Path.join(@baselines, "story-lead-#{width}.png"),
        Path.join(tmp, "story-icon-#{width}.png")
      )
    end

    {:ok, %{}}
  end

  defwhen ~r/^the browser jobs run\z/, _, %{tmp_dir: tmp} do
    assert Enum.any?(StoryPictures.pages(), &(&1.story == "icon"))

    # Only the page of the icon: the other pages have no baseline in this folder.
    env = [{"BASELINES", tmp}, {"PICTURES", Path.join(tmp, "pictures")}, {"UPDATE_BASELINES", ""}]
    {output, status} = StoryPictures.compare(["--grep", " icon"], env)
    run = %{output: output, status: status, tests: 2}
    {:ok, %{results: Enum.map(StoryPictures.test_files(), fn _file -> check(fn -> run end) end)}}
  end

  defthen ~r/^each test file that checks the Storybook pictures fails\z/, _, %{results: results} do
    assert length(results) >= 3
    assert Enum.all?(results, &match?({:failed, _log}, &1))
  end

  defthen ~r/^the log names the story page\z/, _, %{results: results} do
    for {:failed, log} <- results, width <- [1440, 390] do
      assert log =~ ~r/story-icon-#{width}\.png: \d+ pixels differ/, log
    end
  end

  # Scenarios 3 and 4

  defgiven ~r/^a test of the start page that checks a link\z/, _, _ do
    {:ok, %{name: @link}}
  end

  defgiven ~r/^a test that checks the motion of the hero\z/, _, _ do
    {:ok, %{name: @motion}}
  end

  defwhen ~r/^the test opens the start page\z/, _, %{name: name} do
    {:ok, %{output: LandingBrowser.run([name])}}
  end

  # The test runs in no project that allows motion. "the motion stops under reduced motion" proves that the browser of
  # the other projects asks for reduced motion, and that nothing moves there.
  defthen ~r/^the browser asks for reduced motion\z/, _, %{name: name, output: output} do
    assert_passed(output, name, LandingBrowser.reduced())
    for project <- LandingBrowser.motion(), do: refute(output =~ "[#{project}]", output)
  end

  # The test counts the frames that the hero draws, more than none, in the projects that allow motion.
  defthen ~r/^the hero moves\z/, _, %{name: name, output: output} do
    assert_passed(output, name, LandingBrowser.motion())
  end

  # Checks the pictures as each of `files` does, with a stand-in for the browser that ends with `status`.
  defp run_all(files, status) do
    test = self()

    take = fn ->
      send(test, {:took, status})
      %{output: "  2 passed\n", status: status, tests: 2}
    end

    results = Enum.map(files, fn _file -> check(take) end)
    %{results: results, runs: runs(status, 0)}
  end

  # The two lines that each test file of the Storybook pictures runs.
  defp check(take) do
    StoryPictures.assert_passed(StoryPictures.run(take))
    :passed
  rescue
    error in ExUnit.AssertionError -> {:failed, error.message}
  end

  defp runs(status, count) do
    receive do
      {:took, ^status} -> runs(status, count + 1)
    after
      0 -> count
    end
  end
end
