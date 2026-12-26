defmodule Conductor.Features.Conductor46Test do
  # dendral/conductor#46: Conductor shows the Code Conductor landing page at /, not the Phoenix default page. The look
  # is the approved screen test/visual/designs/landing.html of card 248, on the one theme of assets/css/app.css.
  #
  # Scenarios 1 and 2 read the page through Phoenix.ConnTest. Scenario 2 also keeps the rule of the browser pipeline's
  # content security policy, default-src 'self': the page loads only files that Conductor serves, and it holds no
  # inline script or style.
  #
  # The page has no data, so it has one state. Its shared part is the wing mark, wing_mark/1, whose story states are in
  # storybook/screen/wing_mark.story.exs (bar, header, splash): the visual test of the Storybook,
  # test/visual/stories.spec.mjs, snapshots that story page at 1440 px and 390 px. The visual test of the page,
  # "the page matches its design" below, snapshots the real /landing next to test/visual/designs/landing.html at 1440 px and
  # 390 px.
  #
  # The other scenarios are tagged e2e (`mix test --only e2e`, the job e2e of CI): they start Conductor on a free port
  # and run the test of test/visual/landing.spec.mjs that holds the scenario, in a real browser, at 1440 px and 390 px.
  # The Playwright projects landing-* stop motion, as a browser that asks for reduced motion; landing-motion-* allow it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-46.feature"

  # A browser scenario runs its test in four Playwright projects, one after the other, and "nothing flashes while the
  # page loads" waits past 3 seconds in each, so a scenario may take more than ExUnit's 60 s. The tag is a tuple, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  import Phoenix.ConnTest, only: [build_conn: 0, get: 2]

  import Conductor.LandingBrowser, only: [assert_passed: 3, build_assets: 0]

  alias Conductor.LandingBrowser

  @endpoint ConductorWeb.Endpoint
  @reduced LandingBrowser.reduced()
  @motion LandingBrowser.motion()

  # Every browser test of this file: Conductor.LandingBrowser runs them in one Playwright run (conductor#771).
  @tests [
    "the page shows no console error",
    "the motion stops under reduced motion",
    "the page matches its design",
    "nothing flashes while the page loads"
  ]

  # Words of the Phoenix default page (the generated home.html.heex and the generated root layout).
  @phoenix_page [
    "Phoenix Framework",
    "Peace of mind from prototype to production",
    "phoenixframework.org",
    "hexdocs.pm"
  ]

  defgiven ~r/^Conductor runs\z/, _, _ do
    {:ok, %{}}
  end

  # Scenario: The home URL shows the landing page

  defwhen ~r/^the Owner opens \/landing\z/, _, state do
    case state do
      %{browser: true} -> {:ok, %{output: LandingBrowser.run(@tests)}}
      _ -> {:ok, %{conn: get(build_conn(), "/landing")}}
    end
  end

  defthen ~r/^Conductor answers with status 200\z/, _, %{conn: conn} do
    assert conn.status == 200
  end

  defthen ~r/^the page has the heading "(?<heading>[^"]+)"\z/, %{heading: heading}, %{conn: conn} do
    [h1] = conn.resp_body |> LazyHTML.from_document() |> LazyHTML.query("h1") |> Enum.to_list()
    assert h1 |> LazyHTML.text() |> String.split() |> Enum.join(" ") == heading
  end

  defthen ~r/^the page has no text of the Phoenix default page\z/, _, %{conn: conn} do
    for words <- @phoenix_page, do: refute(conn.resp_body =~ words, "the page holds #{words}")
  end

  # Scenario: Each stylesheet and script of the page loads

  defthen ~r/^each stylesheet, script, image and font that the page names answers with status 200\z/,
          _,
          %{conn: conn} do
    build_assets()
    page = LazyHTML.from_document(conn.resp_body)

    # The content security policy allows only Conductor's own files, and no inline script or style.
    [policy] = Plug.Conn.get_resp_header(conn, "content-security-policy")
    assert policy == "default-src 'self'; img-src 'self' data:"
    assert page |> LazyHTML.query("script:not([src]), style, [style]") |> Enum.empty?()

    files =
      for {selector, attribute} <- [
            {"link[href]", "href"},
            {"script[src]", "src"},
            {"img[src]", "src"},
            # The still picture of the hero, which the page loads only when the motion cannot run (conductor#387).
            {"img[data-src]", "data-src"}
          ],
          name <- page |> LazyHTML.query(selector) |> LazyHTML.attribute(attribute),
          do: name

    assert Enum.any?(files, &String.starts_with?(&1, "/assets/css/app.css"))
    assert Enum.any?(files, &String.starts_with?(&1, "/assets/js/app.js"))
    assert "/images/hero-first-frame.webp" in files

    # The fonts are the url() of the stylesheets that name a font file.
    stylesheets = Enum.filter(files, &(&1 =~ ~r/\.css(\?|\z)/))

    fonts =
      for sheet <- stylesheets,
          [url] <-
            Regex.scan(
              ~r/url\(["']?([^"')]+\.(?:woff2?|ttf|otf))\b/,
              get(build_conn(), sheet).resp_body,
              capture: :all_but_first
            ),
          do: url

    assert "/fonts/inter.woff2" in fonts
    assert "/fonts/inter-italic.woff2" in fonts

    for name <- Enum.uniq(files ++ fonts) do
      assert String.starts_with?(name, "/") and not String.starts_with?(name, "//"),
             "#{name} is a file that Conductor serves"

      assert get(build_conn(), name).status == 200, "#{name} answers 200"
    end
  end

  # Scenario: The page shows no browser console error (e2e)

  defwhen ~r/^the Owner opens \/landing in a browser\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^the browser console shows no error\z/, _, %{output: output} do
    assert_passed(output, "the page shows no console error", @reduced ++ @motion)
    assert_passed(output, "the motion stops under reduced motion", @reduced ++ @motion)
  end

  # Scenario: The page matches the design at desktop and phone width (e2e)

  defwhen ~r/^the Owner opens \/landing at 1440 px wide and at 390 px wide\z/, _, _ do
    {:ok, %{output: LandingBrowser.run(@tests)}}
  end

  defthen ~r/^each screenshot shows the sections of the design in its order, with its look\z/,
          _,
          %{output: output} do
    assert_passed(output, "the page matches its design", @reduced)
  end

  # The scenario "The still image fades into the animation" is gone: conductor#387 opens the page on the motion, or on
  # its still picture (test/features/conductor_387_test.exs). The rule that the motion stops under reduced motion
  # stays here, with the console scenario.

  # Scenario: Nothing flashes while the page loads (e2e)

  defgiven ~r/^a slow network\z/, _, _ do
    {:ok, %{browser: true}}
  end

  defthen ~r/^the first paint already has the page's theme, colors and fonts, or only the Conductor icon in the middle of the screen\z/,
          _,
          %{output: output} do
    assert_passed(output, "nothing flashes while the page loads", @reduced ++ @motion)
  end

  defthen ~r/^no frame shows unstyled text, a fallback font, a light flash on the dark theme or a layout jump\z/,
          _,
          %{output: output} do
    assert_passed(output, "nothing flashes while the page loads", @reduced ++ @motion)
  end
end
