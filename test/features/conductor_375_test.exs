defmodule Conductor.Features.Conductor375Test do
  # dendral/conductor#375: the repo builds the public site of conductor.dendral.net, the landing page and the Docs at
  # /docs/, as static files (`mix site.build`), and the landing page links to GitHub and to the Docs.
  #
  # Each scenario builds the site once (Conductor.BuiltSite.build/0) and serves the built folder with a plain static
  # server that sets the headers of site/nginx.conf, its content security policy too. Scenario 1 is tagged e2e
  # (`mix test --only e2e`, the job e2e of CI): a real browser opens the built landing page at 1440 px and 390 px,
  # presses each Docs link, sees no console error (so no file of another site and no inline script or style), and
  # compares the page with the approved baselines of the landing page. Scenario 1 keeps the rule of
  # guides/architecture/ui-and-operations.md "Each link of a page loads a page" for the site: each link of the built
  # landing page to a path of the site loads. Scenario 3 keeps "The site holds static files only" with
  # test/architecture/site_static_only_test.exs. Step patterns end with \z, never a dollar sign: Gitea's fill changes
  # every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-375.feature"

  # The build runs `mix docs`, and scenario 1 runs its browser tests in four Playwright projects.
  @moduletag {:timeout, :timer.minutes(10)}

  import Conductor.LandingBrowser, only: [assert_passed: 3]

  alias Conductor.BuiltSite
  alias Conductor.LandingBrowser

  defgiven ~r/^the site is built from the repo\z/, _, _ do
    {:ok, %{site: BuiltSite.serve(), folder: BuiltSite.build()}}
  end

  # Scenario: A visitor goes from the landing page to the Docs

  defwhen ~r|^the visitor opens / and presses Docs\z|, _, %{site: site} do
    # The hero tests of conductor#387 keep its rule that the built site serves the same page: the page fades in on the
    # motion, or on its still picture.
    tests =
      "the Docs links open the README page|the page shows no console error|the page matches its baseline|" <>
        "the page fades in on the motion|the page fades in on the still picture"

    {:ok, %{output: LandingBrowser.run(tests, site <> "/")}}
  end

  defthen ~r|^/docs/ opens the README page of the Docs\z|, _, %{
    site: site,
    folder: folder,
    output: output
  } do
    all = LandingBrowser.reduced() ++ LandingBrowser.motion()
    assert_passed(output, "the Docs links open the README page", LandingBrowser.reduced())
    assert_passed(output, "the page shows no console error", all)
    assert_passed(output, "the page matches its baseline", LandingBrowser.reduced())
    assert_passed(output, "the page fades in on the motion", LandingBrowser.motion())
    assert_passed(output, "the page fades in on the still picture", all)

    # /docs/ answers the index.html of the Docs, which leads to the README page.
    index = get(site <> "/docs/")
    assert index.status == 200, "/docs/ answers #{index.status}"

    assert [refresh] =
             index.body
             |> LazyHTML.from_document()
             |> query_attr(~s(meta[http-equiv="refresh"]), "content")

    [_delay, "url=" <> main] = String.split(refresh, ~r/;\s*/, parts: 2)

    readme = get(site <> "/docs/" <> main)
    "# " <> heading = "README.md" |> File.stream!() |> Enum.at(0) |> String.trim()
    title = readme.body |> LazyHTML.from_document() |> LazyHTML.query("title") |> LazyHTML.text()

    assert String.starts_with?(title, heading <> " — "),
           "/docs/#{main} is not the README page: #{title}"

    # Each Docs link of the landing page goes to /docs/, in a new tab, as the Docs have no link back.
    landing = get(site <> "/").body |> LazyHTML.from_document()
    docs = LazyHTML.query(landing, ~s(a[href^="/docs"]))
    assert Enum.count(docs) >= 2, "the landing page has no Docs link"

    for link <- docs do
      assert LazyHTML.attribute(link, "href") == ["/docs/"]
      assert_new_tab(link)
    end

    # Each link of the landing page to a path of the site loads a page.
    broken =
      for href <- query_attr(landing, "a[href^='/']", "href"),
          not String.starts_with?(href, "//"),
          (status = get(site <> href).status) != 200,
          do: "#{href} answers #{status}"

    assert broken == [], "These links of the site load no page:\n" <> Enum.join(broken, "\n")

    # No page of the site holds an inline script or style, or names a file of another site: its content security
    # policy, default-src 'self', would block it.
    assert inline_or_outside(folder) == [],
           "These pages of the site break default-src 'self':\n" <>
             Enum.join(inline_or_outside(folder), "\n")
  end

  # Scenario: A visitor goes from the landing page to GitHub

  defwhen ~r|^the visitor opens / and presses GitHub\z|, _, %{site: site} do
    landing = get(site <> "/")
    assert landing.status == 200
    {:ok, %{landing: LazyHTML.from_document(landing.body)}}
  end

  defthen ~r/^the link goes to the GitHub repo of Conductor in a new tab\z/, _, %{
    landing: landing
  } do
    github = Application.fetch_env!(:conductor, :github_url)
    assert github =~ ~r|^https://github\.com/[^/]+/[^/]+\z|
    links = LazyHTML.query(landing, ~s(a[href="#{github}"]))
    assert Enum.count(links) == 2, "the top bar and the end of the page each link to GitHub"
    Enum.each(links, &assert_new_tab/1)
  end

  # Scenario: The site holds no route to the app

  defwhen ~r|^the visitor opens /progress or /controls\z|, _, %{site: site} do
    paths = ~w(/progress /controls /landing /api/cards /live/websocket)
    {:ok, %{statuses: Map.new(paths, &{&1, get(site <> &1).status})}}
  end

  defthen ~r/^the site answers 404\z/, _, %{statuses: statuses} do
    assert Enum.all?(statuses, fn {_path, status} -> status == 404 end), inspect(statuses)
  end

  defp get(url), do: Req.get!(url, redirect: false, retry: false, decode_body: false)

  defp query_attr(html, selector, attribute),
    do: html |> LazyHTML.query(selector) |> Enum.flat_map(&LazyHTML.attribute(&1, attribute))

  defp assert_new_tab(link) do
    assert LazyHTML.attribute(link, "target") == ["_blank"]
    assert "noopener" in (link |> LazyHTML.attribute("rel") |> Enum.flat_map(&String.split/1))
  end

  # Each page of the folder with a script that has no src, a style element or attribute, or a script, stylesheet, icon,
  # image or font of another site.
  defp inline_or_outside(folder) do
    for file <- Path.wildcard(Path.join(folder, "**/*.html")),
        html = file |> File.read!() |> LazyHTML.from_document(),
        problem <- problems(html),
        do: "#{Path.relative_to(file, folder)}: #{problem}"
  end

  defp problems(html) do
    inline =
      for script <- LazyHTML.query(html, "script"),
          LazyHTML.attribute(script, "src") == [],
          do: "an inline script"

    styles =
      if Enum.empty?(LazyHTML.query(html, "style, [style]")), do: [], else: ["an inline style"]

    outside =
      for url <-
            query_attr(html, "script[src], img[src], source[src]", "src") ++
              query_attr(html, "link[href]", "href"),
          String.starts_with?(url, ["http:", "https:", "//"]),
          do: "a file of another site, #{url}"

    Enum.uniq(inline) ++ styles ++ outside
  end
end
