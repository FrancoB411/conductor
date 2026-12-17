defmodule ConductorWeb.StatusPillE2ETest do
  # The status pill while Conductor acts (conductor#492): a real browser opens the story page of the pill at 1440 px
  # and 390 px, with motion allowed, and watches it fold to a pulsing accent dot and extend again, each extended pill of
  # the same width and the dot in the same place (test/visual/status_pill.spec.mjs). Tagged e2e: `mix test` leaves it
  # out, and the job e2e of CI runs it with a browser (`mix test --only e2e`).
  # Not async: it builds the stylesheet and rewrites test/visual/out/stories/.
  use ExUnit.Case, async: false

  alias Conductor.StoryPages

  @moduletag :e2e
  @moduletag timeout: :timer.minutes(5)

  @visual Path.expand("../visual", __DIR__)

  test "the status pill folds and extends from acting, at 1440 px and 390 px" do
    Mix.Task.rerun("tailwind", ["conductor"])
    %{pages: pages} = StoryPages.save()
    assert Enum.any?(pages, &(&1.file == "status_pill.html"))

    {output, status} =
      System.cmd(
        "npx",
        [
          "playwright",
          "test",
          "status_pill.spec.mjs",
          "--project=status-pill-1440",
          "--project=status-pill-390"
        ],
        cd: @visual,
        stderr_to_stdout: true
      )

    assert status == 0, output
    assert output =~ "6 passed", output
  end
end
