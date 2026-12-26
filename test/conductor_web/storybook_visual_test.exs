defmodule ConductorWeb.StorybookVisualTest do
  # The visual test of the Storybook (conductor#248, Step 5): a real browser opens each story page at 1440 px and 390 px
  # and compares one picture of its states with the baseline of test/visual/baselines/ (test/visual/stories.spec.mjs).
  # It shares that run with the other test files that promise the story states (Conductor.StoryPictures, conductor#774).
  # Tagged e2e: `mix test` leaves it out, and the job e2e of CI runs it with a browser (`mix test --only e2e`).
  # Not async: the run builds the stylesheet and rewrites test/visual/out/stories/.
  use ExUnit.Case, async: false

  alias Conductor.StoryPictures

  @moduletag :e2e
  @moduletag timeout: :timer.minutes(10)

  test "each story page looks as its baseline at 1440 px and 390 px" do
    StoryPictures.assert_passed(StoryPictures.run())
  end
end
