defmodule ConductorWeb.StartVisualTest do
  # The visual test of the start page (conductor#363): a real browser opens the page in each theme at 1440 px and 390 px
  # and compares its picture with the baseline of test/visual/baselines/ (test/visual/start.spec.mjs). The Owner
  # approves the pictures on the Card. Tagged e2e: `mix test` leaves it out, and the job e2e of CI runs it with a
  # browser (`mix test --only e2e`). Not async: it builds the stylesheet and writes into test/visual/out/stories/.
  use ExUnit.Case, async: false

  alias Conductor.BrowserAssets

  @moduletag :e2e
  @moduletag timeout: :timer.minutes(10)

  @visual Path.expand("../visual", __DIR__)

  test "the start page looks as its baseline in each theme at 1440 px and 390 px" do
    BrowserAssets.stylesheet()
    %{pages: pages} = ConductorWeb.StartPages.save()

    {output, status} =
      System.cmd(
        "npx",
        ["playwright", "test", "start.spec.mjs", "--project=start-1440", "--project=start-390"],
        cd: @visual,
        stderr_to_stdout: true
      )

    assert status == 0, output
    assert output =~ "#{length(pages) * 2} passed", output
  end
end
