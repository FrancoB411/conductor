defmodule Conductor.Features.Conductor420Test do
  # dendral/conductor#420: a link to conductor.dendral.net shows a preview card in a chat app. A chat app runs no script:
  # it reads only the meta tags of the head of index.html, and it fetches the og:image URL. Scenarios 1 and 2 build the
  # site once (Conductor.BuiltSite.build/0) and serve the built folder as site/nginx.conf does. Scenario 3 reads the
  # pages of the app through the real Endpoint (Phoenix.ConnTest): only the public page names the public URL.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-420.feature"

  import Phoenix.ConnTest

  alias Conductor.BuiltSite

  @endpoint ConductorWeb.Endpoint
  # The build runs `mix docs`.
  @moduletag {:timeout, :timer.minutes(10)}

  @public "https://conductor.dendral.net"

  # The Progress and Controls pages read the database through the StateKeeper.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: A chat app reads the card

  defgiven ~r/^the built site of mix site.build\z/, _, _ do
    {:ok, %{site: BuiltSite.serve()}}
  end

  defwhen ~r/^a reader fetches index.html with no script\z/, _, %{site: site} do
    {:ok, %{head: head(site <> "/index.html")}}
  end

  defthen ~r/^its head names og:title, og:description, og:type website, og:url https:\/\/conductor.dendral.net\/ and og:image with an absolute https URL\z/,
          _,
          %{head: head} do
    assert meta(head, "property", "og:title") == "Conductor"

    assert meta(head, "property", "og:description") ==
             "Leave your agents working. Come back to merged code."

    assert meta(head, "property", "og:type") == "website"
    assert meta(head, "property", "og:url") == @public <> "/"

    image = URI.parse(meta(head, "property", "og:image"))
    assert {image.scheme, image.host} == {"https", "conductor.dendral.net"}
    assert image.path =~ ~r/\.png\z/
    :ok
  end

  defthen ~r/^it names twitter:card summary_large_image and a meta description\z/, _, %{
    head: head
  } do
    assert meta(head, "name", "twitter:card") == "summary_large_image"
    assert meta(head, "name", "description") == meta(head, "property", "og:description")
    :ok
  end

  # Scenario: The share image is served

  defgiven ~r/^the built site\z/, _, _ do
    {:ok, %{site: BuiltSite.serve()}}
  end

  defwhen ~r/^a reader fetches the og:image path\z/, _, %{site: site} do
    path =
      (site <> "/index.html")
      |> head()
      |> meta("property", "og:image")
      |> URI.parse()
      |> Map.fetch!(:path)

    {:ok, %{image: Req.get!(site <> path, retry: false, decode_body: false)}}
  end

  defthen ~r/^it gets a PNG of 1200 by 630 pixels, under 300 KB\z/, _, %{image: image} do
    assert image.status == 200
    assert [type] = Req.Response.get_header(image, "content-type")
    assert type =~ ~r/^image\/png\b/

    assert <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _len::32, "IHDR", width::32, height::32,
             _rest::binary>> = image.body

    assert {width, height} == {1200, 630}
    assert byte_size(image.body) < 300 * 1024
    :ok
  end

  # Scenario: Only the public page advertises itself

  defgiven ~r/^the start page on port 4010 and the Progress and Controls pages\z/, _, _ do
    # /landing is the landing page of the app: the same template as the public page, with the app's assigns.
    {:ok, %{paths: ["/", "/landing", "/progress", "/controls"]}}
  end

  defwhen ~r/^a reader reads their head\z/, _, %{paths: paths} do
    heads =
      for path <- paths,
          do: {path, build_conn() |> get(path) |> html_response(200) |> LazyHTML.from_document()}

    {:ok, %{heads: heads}}
  end

  defthen ~r/^none names og:url or og:image\z/, _, %{heads: heads} do
    for {path, head} <- heads do
      assert meta(head, "property", "og:url") == nil, "#{path} names og:url"
      assert meta(head, "property", "og:image") == nil, "#{path} names og:image"
    end

    :ok
  end

  defp head(url) do
    response = Req.get!(url, retry: false)
    assert response.status == 200
    LazyHTML.from_document(response.body)
  end

  defp meta(head, key, name) do
    case head
         |> LazyHTML.query(~s(head meta[#{key}="#{name}"]))
         |> LazyHTML.attribute("content") do
      [value] -> value
      [] -> nil
    end
  end
end
