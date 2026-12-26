defmodule Conductor.Features.Conductor383Test do
  # dendral/conductor#383: every app page shows the side-panel icon at each width, and the side menu slides in and out
  # smoothly at each width. Only a real browser runs the icon's hook and shows whether the menu slides, so each
  # scenario is tagged e2e (`mix test --only e2e`, the job e2e of CI). Each Then step reads the test of
  # test/visual/side_menu.spec.mjs that holds its browser step, on Progress and Controls, in the project of each width
  # that the scenario names. The first one starts Conductor on a free port and runs all tests of @tests
  # (Conductor.MenuBrowser, conductor#771). The browser test presses the icon itself, so a When step only names the
  # press.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the browser's LiveView processes share the sandbox of the database.
  use Cabbage.Feature, async: false, file: "conductor-383.feature"

  alias Conductor.MenuBrowser

  # The browser steps build the assets and run Playwright, so a step may take more than ExUnit's 60 s. A tuple, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  @wide ["side-menu-1440"]
  @phone ["side-menu-390"]
  @both @wide ++ @phone

  # Every browser test of this file, with the projects of its widths.
  @tests %{
    "the side menu slides out on a wide screen and the page uses the full width" => @wide,
    "the icon shows the menu as closed" => @wide,
    "the side menu slides in again on a wide screen" => @wide,
    "the side menu slides in and out on a phone" => @phone,
    "each page shows the side-panel icon" => @both,
    "the side menu moves only transform and opacity within 250 ms" => @both,
    "the slide has no long task and no layout" => @both,
    "the side menu stays still under reduced motion" => @both
  }

  # The Progress and Controls pages read the database through the StateKeeper.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: The Owner closes the side menu on a wide screen

  defgiven ~r/^the Owner opens Progress at 1440 px wide\z/, _, _ do
    :ok
  end

  defwhen ~r/^the Owner presses the side-panel icon\z/, _, _ do
    :ok
  end

  defthen ~r/^the side menu slides out to the left and the page uses the full width\z/,
          _,
          _ do
    browser("the side menu slides out on a wide screen and the page uses the full width")
  end

  defthen ~r/^the icon shows the menu as closed\z/, _, _ do
    browser("the icon shows the menu as closed")
  end

  # Scenario: The Owner opens it again

  defgiven ~r/^the Owner closed the side menu on Progress at 1440 px wide\z/, _, _ do
    :ok
  end

  defthen ~r/^the side menu slides in from the left\z/, _, _ do
    browser("the side menu slides in again on a wide screen")
  end

  # Scenario: The menu slides both ways on a phone

  defgiven ~r/^the Owner opens Controls at 390 px wide\z/, _, _ do
    :ok
  end

  defwhen ~r/^the Owner opens and then closes the side menu\z/, _, _ do
    :ok
  end

  defthen ~r/^the menu slides in, and then slides out, with no jump\z/, _, _ do
    browser("the side menu slides in and out on a phone")
  end

  # Scenario: The icon shows on each page, and the slide is smooth

  defgiven ~r/^the Owner opens the start page, Progress and Controls at 1440 and 390 px wide\z/,
           _,
           _ do
    :ok
  end

  defthen ~r/^each page shows the side-panel icon\z/, _, _ do
    browser("each page shows the side-panel icon")
  end

  defthen ~r/^the side menu animates only transform and opacity, for at most 250 ms\z/,
          _,
          _ do
    browser("the side menu moves only transform and opacity within 250 ms")
  end

  # A speed test counts work, not wall time (conductor#629): a busy runner makes a slide slow, not slow code. So the
  # browser test reads each slide with test/visual/slide_trace.mjs, which passes a slide of 520 ms with no work.
  defthen ~r/^the side menu slides with no long task and no layout\z/, _, _ do
    assert MenuBrowser.slide_work(MenuBrowser.slide_trace(520)) ==
             %{"marks" => true, "longTasks" => [], "layouts" => 0}

    browser("the slide has no long task and no layout")
  end

  defthen ~r/^the side menu does not move when the browser asks for reduced motion\z/,
          _,
          _ do
    browser("the side menu stays still under reduced motion")
  end

  defp browser(test), do: MenuBrowser.run_once("side_menu.spec.mjs", @tests, test)
end
