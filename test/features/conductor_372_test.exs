defmodule Conductor.Features.Conductor372Test do
  # dendral/conductor#372: the Docs open on the README page. The test builds the real Docs of the repo with `mix docs`
  # into a temporary folder, as the build of a Deploy does into priv/static/docs, and serves the folder at /docs with
  # the Plug.Static of the endpoint. It follows the refresh of index.html to its main page, then each link of that page
  # to another Docs page. The other tests serve a stand-in Docs folder (config/test.exs), so they never see a page that
  # `mix docs` does not write.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-372.feature"

  import ExUnit.CaptureIO
  import Plug.Test

  alias Plug.Static

  @moduletag :tmp_dir
  @moduletag {:timeout, :timer.minutes(2)}

  # Scenario: The Owner opens the Docs

  defgiven ~r/^the Docs are built from the repo\z/, _, %{tmp_dir: tmp} do
    capture_io(:stderr, fn ->
      capture_io(fn -> Mix.Task.rerun("docs", ["--output", tmp, "--formatter", "html"]) end)
    end)

    assert File.exists?(Path.join(tmp, "index.html")), "mix docs wrote no index.html"
    {:ok, %{docs: Static.init(at: "/docs", from: tmp)}}
  end

  defwhen ~r|^the Owner opens /docs/index.html\z|, _, %{docs: docs} do
    index = load(docs, "/docs/index.html")
    assert index.status == 200, "/docs/index.html answers #{index.status}"

    [refresh] =
      index.resp_body
      |> LazyHTML.from_document()
      |> LazyHTML.query(~s(meta[http-equiv="refresh"]))
      |> LazyHTML.attribute("content")

    [_delay, "url=" <> main] = String.split(refresh, ~r/;\s*/, parts: 2)
    {:ok, %{main: "/docs/" <> main}}
  end

  defthen ~r/^the README page loads\z/, _, %{docs: docs, main: main} do
    page = load(docs, main)
    assert page.status == 200, "index.html leads to #{main}, which answers #{page.status}"

    title =
      page.resp_body |> LazyHTML.from_document() |> LazyHTML.query("title") |> LazyHTML.text()

    # ExDoc titles the page of an extra by its first heading: "conductor — conductor v0.1.0" for README.md.
    "# " <> heading = "README.md" |> File.stream!() |> Enum.at(0) |> String.trim()

    assert String.starts_with?(title, heading <> " — "),
           "#{main} is not the README page: #{title}"

    {:ok, %{page: page.resp_body}}
  end

  defthen ~r/^each link of that page to another Docs page loads\z/, _, %{
    docs: docs,
    main: main,
    page: page
  } do
    links = docs_links(page)
    assert links != [], "#{main} links to no other Docs page"

    broken =
      for link <- links,
          (status = load(docs, "/docs/" <> link).status) != 200,
          do: "#{link} answers #{status}"

    assert broken == [], "These links of #{main} load no page:\n" <> Enum.join(broken, "\n")
  end

  # Plug.Static answers each file of the folder, and passes on a path with no file, which then has no status.
  defp load(docs, path) do
    conn = Static.call(conn(:get, path), docs)
    %{conn | status: conn.status || 404}
  end

  # Each link of the page to another page of the Docs: a relative link to an .html file, with no part after #.
  defp docs_links(html) do
    html
    |> LazyHTML.from_document()
    |> LazyHTML.query("a[href]")
    |> Enum.flat_map(&LazyHTML.attribute(&1, "href"))
    |> Enum.map(&(&1 |> String.split("#") |> hd()))
    |> Enum.filter(
      &(String.ends_with?(&1, ".html") and not String.contains?(&1, ":") and
          not String.starts_with?(&1, "/"))
    )
    |> Enum.uniq()
  end
end
