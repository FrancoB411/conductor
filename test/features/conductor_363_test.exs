defmodule Conductor.Features.Conductor363Test do
  # dendral/conductor#363: make start opens the start page, and each link of a page loads a page. The first scenario
  # runs the real start.sh with the stand-ins of Conductor.StartCommand, then the start logic with a browser step whose
  # opener records the URL it opens. The Owner then opens that URL through the real Endpoint (Phoenix.ConnTest), and
  # each Then step finds its value by its element id. The Docs are the stand-in folder of config/test.exs.
  # Scenarios 5 and 6 are tagged e2e (`mix test --only e2e`, the test job of CI): only a real browser runs the JS
  # command of the side-panel icon and shows whether something moves. Each starts Conductor on a free port and runs
  # the test of test/visual/start_menu.spec.mjs that holds its browser step, at 1440 px and 390 px.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the start runs make with the stand-ins of shared fixture folders.
  use Cabbage.Feature, async: false, file: "conductor-363.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Start.Browser
  alias Conductor.StartCommand

  @endpoint ConductorWeb.Endpoint
  @moduletag :tmp_dir
  # The browser steps of scenario 5 build the assets and run Playwright, so a step may take more than ExUnit's 60 s. A
  # tuple, not `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(5)}
  @visual Path.expand("../visual", __DIR__)

  # The Progress and Controls pages read the database through the StateKeeper.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: The Owner starts Conductor

  defgiven ~r/^Conductor does not run\z/, _, %{tmp_dir: tmp} do
    ctx = StartCommand.home(tmp)
    StartCommand.env_file(ctx, ["GITEA_TOKEN=read"])
    {:ok, %{start: ctx}}
  end

  defwhen ~r/^the Owner runs make start\z/, _, %{start: ctx} do
    test = self()

    tools = %{
      find: &if(&1 == "xdg-open", do: "/usr/bin/xdg-open"),
      answers?: fn _url -> true end,
      run: fn program, args -> send(test, {:opened, program, args}) end,
      wait_ms: 0,
      step_ms: 1
    }

    started =
      StartCommand.make_start(ctx, [], File.cwd!(), browser: &Browser.open(&1, tools))

    assert started.code == 0, started.out
    assert started.started.result == :ok
    {:ok, %{started: started}}
  end

  defthen ~r/^the browser opens the start page of Conductor\z/, _, _ do
    assert_received {:opened, "/usr/bin/xdg-open", [url]}
    assert %URI{scheme: "http", host: "127.0.0.1", path: "/"} = URI.parse(url)
    {:ok, %{page: get(build_conn(), URI.parse(url).path)}}
  end

  defthen ~r/^the start page links to the Progress page, the Controls page and the Docs\z/,
          _,
          %{page: page} do
    assert page.status == 200
    doc = LazyHTML.from_document(page.resp_body)
    assert path(href(doc, "#start-progress")) == "/progress"
    assert path(href(doc, "#start-controls")) == "/controls"
    assert path(href(doc, "#start-docs")) == "/docs/index.html"
    :ok
  end

  # Scenario: The Owner opens the Docs

  defgiven ~r/^the Owner is on the start page\z/, _, _ do
    {:ok, view, _html} = live(build_conn(), "/")
    {:ok, %{view: view}}
  end

  defwhen ~r/^the Owner follows the Docs link\z/, _, %{view: view} do
    [link] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#start-docs")
      |> Enum.to_list()

    {:ok, %{link: link, docs: get(build_conn(), href(link))}}
  end

  defthen ~r/^the Docs page loads in a new browser tab\z/, _, %{link: link, docs: docs} do
    # The browser opens a link of target _blank in a new tab; noopener keeps the Docs from reaching the start page.
    assert LazyHTML.attribute(link, "target") == ["_blank"]
    assert link |> LazyHTML.attribute("rel") |> hd() |> String.split() |> Enum.member?("noopener")
    assert docs.status == 200
    # The first page of ExDoc sends the browser on to the README.
    [refresh] =
      docs.resp_body
      |> LazyHTML.from_document()
      |> LazyHTML.query("meta[http-equiv=refresh]")
      |> Enum.to_list()

    [_, next] = Regex.run(~r/url=(.+)\z/, refresh |> LazyHTML.attribute("content") |> hd())
    readme = get(build_conn(), "/docs/" <> next)
    assert readme.status == 200

    assert readme.resp_body
           |> LazyHTML.from_document()
           |> LazyHTML.query("#docs-title")
           |> Enum.count() == 1

    :ok
  end

  defthen ~r/^the start page stays open in its own tab\z/, _, %{view: view, link: link} do
    # A LiveView link (data-phx-link) would replace the start page in its tab; the Docs link is a plain link.
    assert LazyHTML.attribute(link, "data-phx-link") == []
    assert has_element?(view, "#start-links")
    :ok
  end

  # Scenario: The side menu links only to pages that exist

  defgiven ~r/^the Owner is on the Progress page\z/, _, _ do
    {:ok, view, _html} = live(build_conn(), "/progress")
    {:ok, %{view: view}}
  end

  defwhen ~r/^the Owner opens the side menu\z/, _, %{view: view} do
    # The side-panel icon shows the menu in the browser only (a JS command), so the test reads the menu it controls.
    assert has_element?(view, "#nav-toggle[aria-controls=side-menu]")
    menu = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("#side-menu a")
    {:ok, %{menu: Enum.map(menu, &{LazyHTML.text(&1) |> String.trim(), href(&1)})}}
  end

  defthen ~r/^the menu shows Progress, Controls and Docs\z/, _, %{menu: menu} do
    assert Enum.map(menu, &elem(&1, 0)) == ["Progress", "Controls", "Docs"]
    :ok
  end

  defthen ~r/^each link of the menu loads a page\z/, _, %{menu: menu} do
    for {label, path} <- menu do
      assert get(build_conn(), path).status == 200, "#{label}: #{path} does not load"
    end

    :ok
  end

  # Scenario: The logo leads back to the start page

  defwhen ~r/^the Owner clicks the Conductor logo\z/, _, %{view: view} do
    {:ok, start, _html} =
      view
      |> element("#top-bar a[aria-label=Conductor]")
      |> render_click()
      |> follow_redirect(build_conn())

    {:ok, %{start: start}}
  end

  defthen ~r/^the start page loads\z/, _, %{start: start} do
    assert has_element?(start, "#start-links")
    :ok
  end

  defthen ~r/^the Owner can go back to the Progress page and the Controls page from it\z/,
          _,
          %{start: start} do
    assert has_element?(start, "#start-progress[href^='/progress']")
    assert has_element?(start, "#start-controls[href^='/controls']")
    :ok
  end

  # Scenario: The side menu loads closed and opens on the icon (e2e)

  defgiven ~r/^the Owner opens the start page\z/, _, _ do
    {:ok, %{start_url: serve()}}
  end

  defthen ~r/^the side menu is closed, and nothing moves at page load\z/, _, %{start_url: url} do
    browser(url, "the side menu loads closed and still")
    :ok
  end

  # The browser test of the next step presses the icon; this step names the press.
  defwhen ~r/^the Owner presses the side-panel icon\z/, _, _ do
    :ok
  end

  defthen ~r/^the side menu slides in from the left\z/, _, %{start_url: url} do
    browser(url, "the side menu slides in from the left on the icon")
    :ok
  end

  # Scenario: A big card opens its page with the side menu open (e2e)

  defwhen ~r/^the Owner presses the Progress card\z/, _, %{view: view} do
    path = view |> render() |> LazyHTML.from_fragment() |> href("#start-progress")
    {:ok, progress, _html} = live(build_conn(), path)
    {:ok, %{progress: progress}}
  end

  defthen ~r/^the Progress page loads with the side menu open\z/, _, %{progress: progress} do
    assert has_element?(progress, "#side-menu a[aria-current=page]", "Progress")
    refute has_element?(progress, "#side-menu.invisible")
    assert has_element?(progress, "#nav-toggle[aria-expanded=true]")
    :ok
  end

  # The browser test presses the card itself, and watches the menu of the page it opens.
  defthen ~r/^the side menu does not slide in\z/, _, _ do
    browser(serve(), "a big card opens its page with the side menu open and still")
    :ok
  end

  # Builds the assets and starts Conductor on a free port of 127.0.0.1: the URL of its start page, at the host of the
  # endpoint's URL, so its check of the origin lets the LiveView socket in.
  defp serve do
    Mix.Task.run("tailwind", ["conductor"])
    Mix.Task.run("esbuild", ["conductor"])

    server =
      start_supervised!({Bandit, plug: @endpoint, ip: :loopback, port: 0, startup_log: false})

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    "http://localhost:#{port}/"
  end

  # Runs the test of start_menu.spec.mjs named `test` at 1440 px and 390 px, against the start page at `url`; the
  # list reporter prints "✓ <n> [<project>] › start_menu.spec.mjs:<line>:<col> › <test> (<time>)" for each pass.
  defp browser(url, test) do
    projects = ~w(start-menu-1440 start-menu-390)

    {output, status} =
      System.cmd(
        "npx",
        ["playwright", "test", "--grep", test | Enum.map(projects, &"--project=#{&1}")],
        cd: @visual,
        env: [{"START_URL", url}],
        stderr_to_stdout: true
      )

    assert status == 0, output

    for project <- projects do
      assert output =~ ~r/✓\s+\d+\s+\[#{project}\] › start_menu\.spec\.mjs:\d+:\d+ › #{test} \(/u,
             "#{test} passes in #{project}:\n#{output}"
    end
  end

  defp href(%LazyHTML{} = doc, selector), do: doc |> LazyHTML.query(selector) |> href()

  defp href(node), do: node |> LazyHTML.attribute("href") |> hd()

  defp path(href), do: URI.parse(href).path
end
