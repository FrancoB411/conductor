defmodule Conductor.Features.Conductor370Test do
  # dendral/conductor#370: each page of Conductor shows the Conductor wing in the browser tab, dark or light by the
  # color scheme of the browser. Scenario 1 opens each page through the real Endpoint (Phoenix.ConnTest) and loads each
  # icon that the page links. Scenario 2 is tagged e2e (`mix test --only e2e`, the job e2e of CI): only a real browser
  # applies the color scheme inside the SVG icon. It starts Conductor on a free port and runs
  # test/visual/favicon.spec.mjs, which draws the icon of each page as the browser does in light mode.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-370.feature"

  import Phoenix.ConnTest

  alias Conductor.BrowserAssets

  @endpoint ConductorWeb.Endpoint
  @moduletag {:timeout, :timer.minutes(5)}
  @visual Path.expand("../visual", __DIR__)
  @pages ["/", "/progress", "/controls", "/landing"]
  # The wing of favicon.svg, the icon of conductor.dendral.net: its first shape.
  @wing ~s(<path d="M 2 27 C 11 25 17 5 35 4 C 30 7 24 10 19 15 C 12 22 7 27 2 27 Z"/>)

  # The Progress and Controls pages read the database through the StateKeeper.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: The Owner opens a page

  defgiven ~r/^Conductor runs\z/, _, _ do
    :ok
  end

  defwhen ~r/^the Owner opens the start page, the Progress page, the Controls page or the landing page\z/,
          _,
          _ do
    pages =
      for path <- @pages do
        page = get(build_conn(), path)
        assert page.status == 200, "#{path} answers #{page.status}"
        {path, LazyHTML.from_document(page.resp_body)}
      end

    {:ok, %{pages: pages}}
  end

  defthen ~r/^the page links the Conductor favicon\z/, _, %{pages: pages} do
    icons =
      for {path, doc} <- pages do
        icons = %{
          svg: href(doc, ~s(link[rel=icon][type="image/svg+xml"])),
          ico: href(doc, ~s(link[rel=icon][sizes="32x32"])),
          touch: href(doc, "link[rel=apple-touch-icon]")
        }

        assert Enum.all?(Map.values(icons)),
               "#{path} links no Conductor favicon: #{inspect(icons)}"

        icons
      end

    {:ok, %{icons: icons}}
  end

  defthen ~r/^the icon file loads\z/, _, %{icons: icons} do
    for %{svg: svg, ico: ico, touch: touch} <- icons do
      assert loads(svg, "image/svg+xml") =~ @wing
      assert <<0, 0, 1, 0, 1, 0, 32, 32, _::binary>> = loads(ico, "image/vnd.microsoft.icon")
      assert <<0x89, "PNG", _::binary>> = loads(touch, "image/png")
    end

    :ok
  end

  # Scenario: The browser is in light mode

  defgiven ~r/^the browser prefers the light color scheme\z/, _, _ do
    # The project favicon-light of test/visual/playwright.config.mjs opens each page with colorScheme light.
    {:ok, %{project: "favicon-light"}}
  end

  defwhen ~r/^the Owner opens any page\z/, _, _ do
    {:ok, %{url: serve()}}
  end

  defthen ~r/^the tab shows the light version of the icon\z/, _, %{url: url, project: project} do
    test = "each page shows the light icon"

    {output, status} =
      System.cmd("npx", ["playwright", "test", "--grep", test, "--project=#{project}"],
        cd: @visual,
        env: [{"CONDUCTOR_URL", url}],
        stderr_to_stdout: true
      )

    assert status == 0, output

    assert output =~ ~r/✓\s+\d+\s+\[#{project}\] › favicon\.spec\.mjs:\d+:\d+ › #{test} \(/u,
           output

    :ok
  end

  # The path of the icon, in the form the browser reads it: a static path may carry the digest of the file.
  defp href(doc, selector) do
    case doc |> LazyHTML.query(selector) |> LazyHTML.attribute("href") do
      [href | _] -> href
      [] -> nil
    end
  end

  defp loads(href, type) do
    response = get(build_conn(), href)
    assert response.status == 200, "#{href} answers #{response.status}"
    assert [^type <> _] = Plug.Conn.get_resp_header(response, "content-type")
    response.resp_body
  end

  # Starts Conductor on a free port of 127.0.0.1: the URL of its root, at the host of the endpoint's URL.
  defp serve do
    BrowserAssets.stylesheet()
    BrowserAssets.scripts()

    server =
      start_supervised!({Bandit, plug: @endpoint, ip: :loopback, port: 0, startup_log: false})

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    "http://localhost:#{port}"
  end
end
