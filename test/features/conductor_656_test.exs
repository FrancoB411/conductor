defmodule Conductor.Features.Conductor656Test do
  # dendral/conductor#656: the landing page says what Conductor does that an agent alone cannot, in three parts, each
  # with a picture. Its look and its words are the approved screen test/visual/designs/landing.html.
  #
  # Each scenario is tagged e2e (`mix test --only e2e`, the job e2e of CI): it starts Conductor on a free port and runs
  # the test of test/visual/landing.spec.mjs that holds the scenario, in a real browser, at 1440 px and 390 px. The
  # scenarios keep two rules of guides/architecture/ui-and-operations.md: the landing page looks as its approved
  # screen, and the motion of a page stops when the browser asks for reduced motion. Step patterns end with \z, never
  # a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-656.feature"

  # A scenario runs its test in up to four Playwright projects, one after the other, so it may take more than ExUnit's
  # 60 s. The tag is a tuple: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  import Conductor.LandingBrowser, only: [assert_passed: 3]

  alias Conductor.LandingBrowser

  @reduced LandingBrowser.reduced()
  @motion LandingBrowser.motion()

  @promise "the promise links to its three parts"
  @moves "the pictures move"
  @still "no picture moves under reduced motion"
  @reads "each text past the hero reads in both themes"
  @fits "the page has no sideways scroll"

  # Every browser test of this file: Conductor.LandingBrowser runs them in one Playwright run (conductor#771).
  @tests [@promise, @moves, @still, @reads, @fits]

  # Scenario: A visitor reads the promise and its three parts

  defgiven ~r/^a visitor on the landing page\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^the visitor scrolls past the hero\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  # One browser test holds the heading, its links and the order of the sections.
  defthen ~r/^a heading reads "Your agents do the work\. Conductor makes sure they\.\.\."\z/,
          _,
          %{output: output} do
    assert_passed(output, @promise, @reduced ++ @motion)
  end

  defthen ~r/^three links under it read "Finish the job", "Your way" and "Without breaking everything"\z/,
          _,
          %{output: output} do
    assert_passed(output, @promise, @reduced ++ @motion)
  end

  defthen ~r/^each link leads to the section of the same name, in the same order\z/,
          _,
          %{output: output} do
    assert_passed(output, @promise, @reduced ++ @motion)
  end

  # Scenario: The pictures move

  defgiven ~r/^a browser that allows motion\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^the visitor reaches the Lane cards and the steps\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the pill of the front Lane card changes from Working to CI, Queued, Merging and Merged\z/,
          _,
          %{output: output} do
    assert_passed(output, @moves, @motion)
  end

  defthen ~r/^the next Lane card shows as the front one slides away\z/, _, %{output: output} do
    assert_passed(output, @moves, @motion)
  end

  defthen ~r/^each old step gets a line through it, in the accent green\z/,
          _,
          %{output: output} do
    assert_passed(output, @moves, @motion)
  end

  # Scenario: The browser asks for reduced motion

  defgiven ~r/^a browser that asks for reduced motion\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^the visitor opens the landing page\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^no Lane card moves\z/, _, %{output: output} do
    assert_passed(output, @still, @reduced)
  end

  defthen ~r/^each old step already has its line, and each new step is readable\z/,
          _,
          %{output: output} do
    assert_passed(output, @still, @reduced)
  end

  # Scenario: The visitor switches the theme

  defwhen ~r/^the visitor presses the theme switch\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^every section and every picture changes between light and dark\z/,
          _,
          %{output: output} do
    assert_passed(output, @reads, @reduced)
  end

  defthen ~r/^each text past the hero has a contrast of at least 4\.5 to 1 with what lies behind it\z/,
          _,
          %{output: output} do
    assert_passed(output, @reads, @reduced)
  end

  # Scenario: The page fits a phone

  defgiven ~r/^a screen 390 px wide\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^the visitor scrolls the whole page\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the page has no sideways scroll\z/, _, %{output: output} do
    assert_passed(output, @fits, ["landing-390", "landing-motion-390"])
  end
end
