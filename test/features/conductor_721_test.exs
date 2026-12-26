defmodule Conductor.Features.Conductor721Test do
  # dendral/conductor#721: the light theme draws each line, outline button and hero text with enough contrast. Each
  # scenario is tagged e2e (`mix test --only e2e`, the job e2e of CI): it starts Conductor on a free port and runs the
  # test of test/visual/landing.spec.mjs that holds the scenario, in a real browser: the lines at 1440 px and 390 px, the
  # button and the hero at 390 px with motion.
  # test/conductor_web/components/line_contrast_test.exs holds the rules of the theme and of the outline button.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-721.feature"

  # A scenario reads the whole loop of the motion, so it may take more than ExUnit's 60 s.
  # The tag is a tuple: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(8)}

  import Conductor.LandingBrowser, only: [assert_passed: 3]

  alias Conductor.LandingBrowser

  @phone ["landing-motion-390"]

  @lines "the lines of the light theme are visible"
  @button "an outline button has the border of its text"
  @hero "the hero reads while its picture moves"

  # Every browser test of this file: Conductor.LandingBrowser runs them in one Playwright run (conductor#771).
  @tests [@lines, @button, @hero]

  defgiven ~r/^the light theme(?: and a window that is 390 px wide)?\z/, _, _ do
    {:ok, %{}}
  end

  # Scenario: The lines of the light theme are visible

  defwhen ~r/^the visitor opens a page with cards and dividers\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the line color has a contrast of at least 3 to 1 against the page and against a card\z/,
          _,
          %{output: output} do
    assert_passed(output, @lines, LandingBrowser.reduced())
  end

  # Scenario: An outline button has a border in the color of its text

  defwhen ~r/^the visitor opens the landing page\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the border of "Read the docs" has the color of its text\z/, _, %{output: output} do
    assert_passed(output, @button, @phone)
  end

  # The same test checks it, at each moment of the motion.
  defthen ~r/^that border has a contrast of at least 3 to 1 against the picture behind it\z/,
          _,
          %{output: output} do
    assert_passed(output, @button, @phone)
  end

  # Scenario: The hero reads well while its picture moves

  defwhen ~r/^the picture of the hero moves behind the text\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  # One browser test checks the three steps, in the light and in the dark theme.
  defthen ~r/^(?:the headline has a contrast of at least 3 to 1|the subtitle has a contrast of at least 4\.5 to 1|no letter has a glow)\z/,
          _,
          %{output: output} do
    assert_passed(output, @hero, @phone)
  end
end
