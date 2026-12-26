defmodule Conductor.Features.Conductor364Test do
  # dendral/conductor#364: the landing page has the theme switch of the top bar, each page starts in the system's theme
  # until the visitor chooses one, the subtitle under the headline reads in light mode, the rows of "Make it yours",
  # the default tools, show no icon, and a heading under the hero states the promise of Conductor.
  #
  # Each scenario is tagged e2e (`mix test --only e2e`, the job e2e of CI): it starts Conductor on a free port and runs
  # the test of test/visual/landing.spec.mjs that holds the scenario, in a real browser, at 1440 px and 390 px.
  # Scenarios 1 and 2 keep the rule of guides/architecture/ui-and-operations.md: each page has the theme switch and
  # starts in the system theme. Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign
  # in test/**.
  use Cabbage.Feature, async: false, file: "conductor-364.feature"

  # A scenario runs its test in four Playwright projects, one after the other, so it may take more than ExUnit's 60 s.
  # The tag is a tuple: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  import Conductor.LandingBrowser, only: [assert_passed: 3]

  alias Conductor.LandingBrowser

  @all LandingBrowser.reduced() ++ LandingBrowser.motion()

  # Every browser test of this file: Conductor.LandingBrowser runs them in one Playwright run (conductor#771).
  @tests [
    "the theme switch changes the theme",
    "the page matches its baseline",
    "a new visitor gets the system theme",
    "the subtitle reads in light mode",
    "the tools section shows no icons",
    "a heading under the hero states the promise"
  ]

  # Scenario: A visitor switches the theme on the landing page

  defgiven ~r/^a visitor on the landing page\z/, _, _ do
    {:ok, %{}}
  end

  # The run also takes the pictures of the page in light and dark, the baselines that the Owner approves.
  defwhen ~r/^the visitor presses the theme switch\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the landing page changes between light and dark\z/, _, %{output: output} do
    assert_passed(output, "the theme switch changes the theme", LandingBrowser.reduced())
    assert_passed(output, "the page matches its baseline", LandingBrowser.reduced())
  end

  # Scenario: A new visitor gets the system theme

  defgiven ~r/^a visitor who chose no theme\z/, _, _ do
    {:ok, %{}}
  end

  defgiven ~r/^the system theme is dark\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^the visitor opens any page of Conductor\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the page shows the dark theme\z/, _, %{output: output} do
    assert_passed(output, "a new visitor gets the system theme", LandingBrowser.reduced())
  end

  # Scenario: The subtitle reads in light mode

  defgiven ~r/^the light theme\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^a visitor opens the landing page\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the subtitle under the headline has a contrast of at least 4\.5 to 1 with what lies behind it\z/,
          _,
          %{output: output} do
    assert_passed(output, "the subtitle reads in light mode", @all)
  end

  # Scenario: The tools section shows no icons

  defwhen ~r/^the visitor scrolls to "Make it yours"\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^no row of the section shows an icon\z/, _, %{output: output} do
    assert_passed(output, "the tools section shows no icons", @all)
  end

  # The same test checks it: over 2.5 s, nothing in the section moves.
  defthen ~r/^nothing in the section moves\z/, _, %{output: output} do
    assert_passed(output, "the tools section shows no icons", @all)
  end

  # Scenario: A heading under the hero states the promise

  defwhen ~r/^the visitor scrolls past the hero\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^a heading reads "Your agents do the work\. Conductor makes sure they\.\.\."\z/,
          _,
          %{output: output} do
    assert_passed(output, "a heading under the hero states the promise", LandingBrowser.reduced())
  end

  # The same test checks the order: the heading follows the hero's headline, and the section comes next.
  defthen ~r/^it comes before the section "Finish the job"\z/,
          _,
          %{output: output} do
    assert_passed(output, "a heading under the hero states the promise", LandingBrowser.reduced())
  end
end
