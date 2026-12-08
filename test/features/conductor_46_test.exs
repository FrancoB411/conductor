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
  # The other scenarios are tagged e2e (`mix test --only e2e`, the test job of CI): they start Conductor on a free port
  # and run the test of test/visual/landing.spec.mjs that holds the scenario, in a real browser, at 1440 px and 390 px.
  # The Playwright projects landing-* stop motion, as a browser that asks for reduced motion; landing-motion-* allow it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-46.feature"

  # A browser scenario runs its test in four Playwright projects, one after the other, and "nothing flashes while the
  # page loads" waits past 3 seconds in each, so a scenario may take more than ExUnit's 60 s. The tag is a tuple, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}

  import Phoenix.ConnTest, only: [build_conn: 0, get: 2]

  @endpoint ConductorWeb.Endpoint
  @visual Path.expand("../visual", __DIR__)
  @reduced ~w(landing-1440 landing-390)
  @motion ~w(landing-motion-1440 landing-motion-390)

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
      %{browser: tests} -> {:ok, %{output: playwright(tests)}}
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
            {"img[src]", "src"}
          ],
          name <- page |> LazyHTML.query(selector) |> LazyHTML.attribute(attribute),
          do: name

    assert Enum.any?(files, &String.starts_with?(&1, "/assets/css/app.css"))
    assert Enum.any?(files, &String.starts_with?(&1, "/assets/js/app.js"))
    assert "/images/hero-threshold.webp" in files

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
    {:ok, %{output: playwright("the page shows no console error")}}
  end

  defthen ~r/^the browser console shows no error\z/, _, %{output: output} do
    assert_passed(output, "the page shows no console error", @reduced ++ @motion)
  end

  # Scenario: The page matches the design at desktop and phone width (e2e)

  defwhen ~r/^the Owner opens \/landing at 1440 px wide and at 390 px wide\z/, _, _ do
    {:ok, %{output: playwright("the page matches its design")}}
  end

  defthen ~r/^each screenshot shows the sections of the design in its order, with its look\z/,
          _,
          %{output: output} do
    assert_passed(output, "the page matches its design", @reduced)
  end

  # Scenario: The still image fades into the animation (e2e); the run also proves the Card's rule that the motion
  # stops when the browser asks for reduced motion.

  defgiven ~r/^a browser that allows motion\z/, _, _ do
    {:ok,
     %{browser: "the still picture fades into the motion|the motion stops under reduced motion"}}
  end

  defthen ~r/^the hero first shows hero-threshold\.webp\z/, _, %{output: output} do
    assert_passed(output, "the still picture fades into the motion", @motion)
  end

  defthen ~r/^the animation fades in over the still image once its first frame is drawn, with no jump\z/,
          _,
          %{output: output} do
    assert_passed(output, "the still picture fades into the motion", @motion)
    assert_passed(output, "the motion stops under reduced motion", @reduced ++ @motion)
  end

  # Scenario: Nothing flashes while the page loads (e2e)

  defgiven ~r/^a slow network\z/, _, _ do
    {:ok, %{browser: "nothing flashes while the page loads"}}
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

  # The app's stylesheet and scripts, and the stylesheet of the designs; Mix runs each build once in a test run.
  defp build_assets do
    Mix.Task.run("tailwind", ["conductor"])
    Mix.Task.run("esbuild", ["conductor"])
  end

  # Starts Conductor on a free port of 127.0.0.1 and runs the tests of landing.spec.mjs whose names match `tests`, in
  # each landing project. Returns the output of the run, which must succeed.
  defp playwright(tests) do
    build_assets()
    Mix.Task.run("tailwind", ["designs"])

    server =
      start_supervised!({Bandit, plug: @endpoint, ip: :loopback, port: 0, startup_log: false})

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    projects = Enum.map(@reduced ++ @motion, &"--project=#{&1}")

    {output, status} =
      System.cmd("npx", ["playwright", "test", "--grep", tests | projects],
        cd: @visual,
        env: [{"LANDING_URL", "http://127.0.0.1:#{port}/landing"}],
        stderr_to_stdout: true
      )

    assert status == 0, output
    output
  end

  # The list reporter prints one line for each test and project: "✓ <n> [<project>] › landing.spec.mjs:<line>:<col> ›
  # <test> (<time>)".
  defp assert_passed(output, test, projects) do
    for project <- projects do
      assert output =~ ~r/✓\s+\d+\s+\[#{project}\] › landing\.spec\.mjs:\d+:\d+ › #{test} \(/u,
             "#{test} passes in #{project}:\n#{output}"
    end
  end
end
