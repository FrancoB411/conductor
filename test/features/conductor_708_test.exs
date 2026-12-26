defmodule Conductor.Features.Conductor708Test do
  # dendral/conductor#708: the landing page uses the Owner's words. Each scenario is tagged e2e (`mix test --only e2e`,
  # the job e2e of CI): it starts Conductor on a free port and runs the test of test/visual/landing.spec.mjs that holds
  # the scenario, in a real browser, at 1440 px and 390 px. The texts that a step names are also the arguments of the
  # step, and the step finds each one in the spec, so the scenario and its browser test never drift apart.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-708.feature"

  # A scenario runs its test in two Playwright projects, one after the other, so it may take more than ExUnit's 60 s.
  # The tag is a tuple: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  import Conductor.LandingBrowser, only: [assert_passed: 3]

  alias Conductor.LandingBrowser

  @projects LandingBrowser.reduced()
  @spec_file Path.expand("../visual/landing.spec.mjs", __DIR__)

  @promises "the page says the promises in the Owner's words"
  @easy "the steps come first and each block names what the visitor gets"
  @learn "Learn more leads to the promise"
  @balance "the hero has the same space above and below its words"

  # Every browser test of this file: Conductor.LandingBrowser runs them in one Playwright run (conductor#771).
  @tests [@promises, @easy, @learn, @balance]

  defgiven ~r/^a visitor on the landing page\z/, _, _ do
    {:ok, %{}}
  end

  # Scenario: A visitor reads the promises

  defwhen ~r/^the visitor reads the hero, the promise and its three sections\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the hero says "(?<text>.+)"\z/, %{text: text}, %{output: output} do
    assert_checked(output, @promises, text)
  end

  defthen ~r/^a heading reads "(?<text>.+)"\z/, %{text: text}, %{output: output} do
    assert_checked(output, @promises, text)
  end

  defthen ~r/^the page says "(?<text>.+)"\z/, %{text: text}, %{output: output} do
    assert_checked(output, @promises, text)
  end

  defthen ~r/^the page does not say "(?<text>.+)"\z/, %{text: text}, %{output: output} do
    assert_checked(output, @promises, text)
  end

  # Scenario: A visitor reads how easy it is

  defwhen ~r/^the visitor reads the section "It's easy to use"\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the steps come first, with no heading "Start"\z/, _, %{output: output} do
    assert_passed(output, @easy, @projects)
  end

  defthen ~r/^the crossed-out step "(?<old>.+)" has the new step "(?<new>.+)"\z/,
          %{old: old, new: new},
          %{output: output} do
    assert_checked(output, @easy, old)
    assert_checked(output, @easy, new)
  end

  defthen ~r/^its text says "(?<text>.+)"\z/, %{text: text}, %{output: output} do
    assert_checked(output, @easy, text)
  end

  defthen ~r/^the heading beside the (?:graph|list of tools) says "(?<text>.+)"\z/,
          %{text: text},
          %{output: output} do
    assert_checked(output, @easy, text)
  end

  # Scenario: A visitor wants to learn more

  defwhen ~r/^the visitor clicks "Learn more"\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the page scrolls to "Your agents do the work\."\z/, _, %{output: output} do
    assert_passed(output, @learn, @projects)
  end

  # The same test checks it: the heading stops 16 px below the header.
  defthen ~r/^the header does not cover that heading\z/, _, %{output: output} do
    assert_passed(output, @learn, @projects)
  end

  # The Success Criterion of the hero's two spaces, which no scenario of the Story holds.
  @tag :e2e
  test "the hero has the same space above and below its words" do
    assert_passed(LandingBrowser.run(@tests), @balance, @projects)
  end

  # The browser test passed at each width, and its body names the text.
  defp assert_checked(output, test, text) do
    assert_passed(output, test, @projects)
    [_, rest] = @spec_file |> File.read!() |> String.split(~s|test("#{test}"|)
    [body | _] = String.split(rest, "\n})\n", parts: 2)
    assert body =~ text, "the browser test \"#{test}\" does not check \"#{text}\""
    :ok
  end
end
