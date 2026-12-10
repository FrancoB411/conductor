defmodule Conductor.Features.Conductor440Test do
  # dendral/conductor#440: the preview card of conductor.dendral.net shows the repo's avatar, the green wing on the dark
  # background, as a square. A chat app shows its image as a thumbnail of about 100 px, and only one bold shape reads
  # at that size; the chat app prints the title and the tagline as text beside it. The steps build the site once
  # (Conductor.BuiltSite.build/0) and serve the built folder as site/nginx.conf does, as conductor#420 does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-440.feature"

  import Conductor.BuiltSite, only: [head: 1, meta: 3]

  alias Conductor.BuiltSite

  # The build runs `mix docs`.
  @moduletag {:timeout, :timer.minutes(10)}

  # Scenario: A chat app reads the avatar

  defgiven ~r/^the built site of mix site.build\z/, _, _ do
    {:ok, %{site: BuiltSite.serve()}}
  end

  defwhen ~r/^a reader fetches index.html with no script\z/, _, %{site: site} do
    {:ok, %{head: head(site <> "/index.html")}}
  end

  defthen ~r/^its og:image is https:\/\/conductor.dendral.net\/images\/avatar.png\z/, _, %{
    head: head
  } do
    assert meta(head, "property", "og:image") == "https://conductor.dendral.net/images/avatar.png"
    :ok
  end

  defthen ~r/^og:image:width and og:image:height are 1024\z/, _, %{head: head} do
    assert meta(head, "property", "og:image:width") == "1024"
    assert meta(head, "property", "og:image:height") == "1024"
    :ok
  end

  defthen ~r/^twitter:card is summary\z/, _, %{head: head} do
    assert meta(head, "name", "twitter:card") == "summary"
    :ok
  end

  # Scenario: The avatar is served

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

  defthen ~r/^it gets a PNG of 1024 by 1024 pixels, under 300 KB\z/, _, %{image: image} do
    assert image.status == 200
    assert [type] = Req.Response.get_header(image, "content-type")
    assert type =~ ~r/^image\/png\b/

    assert <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _len::32, "IHDR", width::32, height::32,
             _rest::binary>> = image.body

    assert {width, height} == {1024, 1024}
    assert byte_size(image.body) < 300 * 1024
    :ok
  end
end
