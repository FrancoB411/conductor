defmodule ConductorWeb.StorybookVisualTest do
  # The visual test of the Storybook (conductor#248, Step 5): a real browser opens each story page at 1440 px and 390 px
  # and compares one picture of its states with the baseline of test/visual/baselines/ (test/visual/stories.spec.mjs).
  # Tagged e2e: `mix test` leaves it out, and the job e2e of CI runs it with a browser (`mix test --only e2e`).
  # Not async: it builds the stylesheet and rewrites test/visual/out/stories/.
  use ExUnit.Case, async: false

  @moduletag :e2e
  @moduletag timeout: :timer.minutes(10)

  @visual Path.expand("../visual", __DIR__)

  test "each story page looks as its baseline at 1440 px and 390 px" do
    # The story pages load the app's stylesheet, which `mix tailwind conductor` builds into priv/static.
    Mix.Task.rerun("tailwind", ["conductor"])
    %{pages: pages} = Conductor.StoryPages.save()
    assert pages != []

    # Only stories.spec.mjs: progress.spec.mjs reads the pages that conductor_182_test.exs saves.
    {output, status} =
      System.cmd(
        "npx",
        ["playwright", "test", "stories.spec.mjs", "--project=1440", "--project=390"],
        cd: @visual,
        stderr_to_stdout: true
      )

    assert status == 0, output

    # One test per page and theme at each width: the parts of the Engineers panel run in the light theme too.
    tests = pages |> Enum.map(&length(&1.themes)) |> Enum.sum()
    assert output =~ "#{tests * 2} passed", output
  end
end
