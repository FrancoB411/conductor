defmodule Conductor.Features.Conductor716Test do
  # dendral/conductor#716: on a desktop the title of the intro spans the page, and the three promises stand beside the
  # Lane cards at the same height. Each scenario is tagged e2e (`mix test --only e2e`, the job e2e of CI): it starts
  # Conductor on a free port and runs the test of test/visual/landing.spec.mjs that measures the page in a real browser.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-716.feature"

  # A scenario runs its test in up to four Playwright projects, one after the other, so it may take more than ExUnit's
  # 60 s. The tag is a tuple: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  import Conductor.LandingBrowser, only: [assert_passed: 3]

  alias Conductor.LandingBrowser

  # The browser test of each window width, and the projects that run it: it skips the projects of the other width.
  @desktop {"the promises stand beside the Lane cards on a desktop",
            ~w(landing-1440 landing-motion-1440)}
  @phone {"the intro stacks in one column on a phone", ~w(landing-390 landing-motion-390)}

  # Every browser test of this file: Conductor.LandingBrowser runs them in one Playwright run (conductor#771).
  @tests [elem(@desktop, 0), elem(@phone, 0)]

  defgiven ~r/^a browser window that is 1200 px wide\z/, _, _ do
    {:ok, %{check: @desktop}}
  end

  defgiven ~r/^a browser window that is 390 px wide\z/, _, _ do
    {:ok, %{check: @phone}}
  end

  defwhen ~r/^the visitor scrolls to the intro\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  # One browser test measures the title, the promises and the Lane cards of a window, so both steps read its result.
  defthen ~r/^the title "Your agents do the work\. Conductor makes sure they\.\.\." takes two lines above both columns\z/,
          _,
          %{check: {test, projects}, output: output} do
    assert_passed(output, test, projects)
  end

  defthen ~r/^the three promises and the Lane cards start and end at the same height\z/,
          _,
          %{check: {test, projects}, output: output} do
    assert_passed(output, test, projects)
  end

  defthen ~r/^the title, the three promises and the Lane cards stack in one column\z/,
          _,
          %{check: {test, projects}, output: output} do
    assert_passed(output, test, projects)
  end

  defthen ~r/^the space between them is the same as before\z/,
          _,
          %{check: {test, projects}, output: output} do
    assert_passed(output, test, projects)
  end
end
