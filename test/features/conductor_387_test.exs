defmodule Conductor.Features.Conductor387Test do
  # dendral/conductor#387: the landing page fades in straight onto the hero motion, and it loads the still picture, a
  # capture of the motion's first frame, only when the motion cannot run. The start page shows the same scene, under the
  # same splash (the Owner, 2026-12-09 12:50 PM).
  #
  # Each scenario is tagged e2e (`mix test --only e2e`, the job e2e of CI): only a real browser draws the motion,
  # fetches the picture and fades the page in. Each starts Conductor on a free port and runs the tests of
  # test/visual/landing.spec.mjs that hold its steps, at 1440 px and 390 px. The projects `landing-*` ask for reduced
  # motion; in `landing-motion-*` the motion runs, and the tests of a failed motion make it fail there.
  #
  # The rules of the Card keep these checks: the splash still waits for Inter ("nothing flashes while the page loads" of
  # test/visual/landing.spec.mjs), the canvases stay hidden under reduced motion ("the motion stops under reduced
  # motion" of the same file), and the built public site serves the same page (test/features/conductor_375_test.exs
  # runs the tests of the first two scenarios on it).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-387.feature"

  # Each scenario runs its tests in four Playwright projects, and a failed motion waits 3 seconds.
  @moduletag {:timeout, :timer.minutes(5)}

  import Conductor.LandingBrowser, only: [assert_passed: 3]

  alias Conductor.LandingBrowser

  @reduced LandingBrowser.reduced()
  @motion LandingBrowser.motion()

  # Every browser test of this file: Conductor.LandingBrowser runs them in one Playwright run (conductor#771).
  @tests [
    "the page fades in on the motion",
    "the page fades in on the still picture",
    "the still picture is the first frame of the motion in each look",
    "the start page opens on the motion",
    "the start page opens on the still picture"
  ]

  # Scenario: The motion runs

  defgiven ~r/^a browser that runs the hero motion\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^the reader opens the landing page\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the wing mark shows until Inter and the first frame of the motion are ready\z/,
          _,
          %{output: output} do
    assert_passed(output, "the page fades in on the motion", @motion)
  end

  defthen ~r/^the page fades in with the motion already drawn\z/, _, %{output: output} do
    assert_passed(output, "the page fades in on the motion", @motion)
  end

  defthen ~r/^the browser never requests the still picture\z/, _, %{output: output} do
    assert_passed(output, "the page fades in on the motion", @motion)
  end

  # Scenario: The motion cannot run

  defgiven ~r/^a browser with reduced motion, or where the motion fails to draw its first frame\z/,
           _,
           _ do
    {:ok, %{}}
  end

  # The capture holds in the light and in the graphite look: one picture with the alpha of the canvases serves both.
  defthen ~r/^the page loads the still picture, a capture of the motion's first frame\z/,
          _,
          %{output: output} do
    assert_passed(output, "the page fades in on the still picture", @reduced ++ @motion)

    assert_passed(
      output,
      "the still picture is the first frame of the motion in each look",
      @motion
    )
  end

  defthen ~r/^the page fades in on that picture\z/, _, %{output: output} do
    assert_passed(output, "the page fades in on the still picture", @reduced ++ @motion)
  end

  defthen ~r/^the canvases stay hidden\z/, _, %{output: output} do
    assert_passed(output, "the page fades in on the still picture", @reduced ++ @motion)
  end

  # Scenario: The start page

  defgiven ~r/^the start page, which shows the same scene \(start_live\.ex:59\)\z/, _, _ do
    {:ok, %{}}
  end

  defwhen ~r/^the reader opens it\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^it shows the wing mark until Inter and the chosen hero are ready, and fades in as the landing page does\z/,
          _,
          %{output: output} do
    assert_passed(output, "the start page opens on the motion", @motion)
    assert_passed(output, "the start page opens on the still picture", @reduced ++ @motion)
  end

  defthen ~r/^it follows the same two scenarios\z/, _, %{output: output} do
    assert_passed(output, "the start page opens on the motion", @motion)
    assert_passed(output, "the start page opens on the still picture", @reduced ++ @motion)
  end
end
