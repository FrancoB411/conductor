defmodule Conductor.Architecture.EachLinkLoadsAPageTest do
  # guides/architecture/ui-and-operations.md, "Each link of a page loads a page" and "Each page leads back to the start
  # page" (conductor#363): the test opens each page of Conductor through the real Endpoint, follows each link to a path
  # of Conductor, with its query, and opens each page it finds the same way. Each link must answer 200, and each page
  # of the app must link back to the start page, /. A link to another site, or to a part of the same page (#...), is no
  # path of Conductor. The Docs are the stand-in folder of config/test.exs; the test does not follow the links inside
  # the Docs, which ExDoc writes: test/features/conductor_372_test.exs builds the real Docs and follows them. Each link to the Docs must open a new browser tab, as the Docs have no link back to
  # Conductor (`target="_blank"` with `rel="noopener"`, "The Docs open in a new tab").
  use ConductorWeb.ConnCase, async: false

  # The pages that no link may reach: the start page, and the landing page, which the public site shows (conductor#375).
  @roots ["/", "/landing"]

  test "each link of each page of Conductor loads a page", %{conn: conn} do
    broken = crawl(conn, @roots, MapSet.new(), [])

    assert broken == [],
           "These links load no page or open the Docs in the same tab, or these pages lead not back to /:\n" <>
             Enum.join(broken, "\n")
  end

  defp crawl(_conn, [], _seen, broken), do: Enum.reverse(broken)

  defp crawl(conn, [path | rest], seen, broken) do
    if MapSet.member?(seen, path) do
      crawl(conn, rest, seen, broken)
    else
      seen = MapSet.put(seen, path)
      response = get(recycle(conn), path)

      cond do
        response.status != 200 ->
          crawl(conn, rest, seen, ["#{path} answers #{response.status}" | broken])

        String.starts_with?(path, "/docs/") ->
          crawl(conn, rest, seen, broken)

        true ->
          links = links(response.resp_body)
          crawl(conn, rest ++ links, seen, errors(path, links, response.resp_body) ++ broken)
      end
    end
  end

  # Each page leads back to the start page (conductor#363), but the landing page: it is for visitors, and the public
  # site shows it (conductor#375).
  defp back(path, links) do
    if path in ["/", "/landing"] or "/" in links, do: [], else: ["#{path} has no link to /"]
  end

  defp errors(path, links, html), do: back(path, links) ++ same_tab(path, html)

  # Each link of the page to the Docs that does not open a new tab.
  defp same_tab(path, html) do
    for link <- html |> LazyHTML.from_document() |> LazyHTML.query("a[href^='/docs']"),
        LazyHTML.attribute(link, "target") != ["_blank"] or
          "noopener" not in (link |> LazyHTML.attribute("rel") |> Enum.flat_map(&String.split/1)),
        do:
          "#{path} links to the Docs in the same tab: #{link |> LazyHTML.attribute("href") |> hd()}"
  end

  defp links(html) do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query("a[href]")
    |> Enum.flat_map(&LazyHTML.attribute(&1, "href"))
    |> Enum.filter(&(String.starts_with?(&1, "/") and not String.starts_with?(&1, "//")))
    |> Enum.map(&target/1)
  end

  # The path and the query of a link, as the browser loads it: a big card of the start page links to its page with
  # `?menu=open`, so the test loads that page with its side menu open. The part after # stays in the browser.
  defp target(href) do
    case URI.parse(href) do
      %URI{path: path, query: nil} -> path
      %URI{path: path, query: query} -> path <> "?" <> query
    end
  end
end
