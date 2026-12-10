defmodule Conductor.Features.Conductor420Test do
  # dendral/conductor#420: a link to conductor.dendral.net shows a preview card in a chat app. A chat app runs no script:
  # it reads only the meta tags of the head of index.html. Scenario 1 builds the site once (Conductor.BuiltSite.build/0)
  # and serves the built folder as site/nginx.conf does. Scenario 2 reads the pages of the app through the real Endpoint
  # (Phoenix.ConnTest): only the public page names the public URL. conductor#440 changed the image of the card to the
  # square avatar: test/features/conductor_440_test.exs checks the image, its size, twitter:card, and that the site
  # serves it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: false, file: "conductor-420.feature"

  import Phoenix.ConnTest

  import Conductor.BuiltSite, only: [head: 1, meta: 3]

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

  defthen ~r/^it names a meta description\z/, _, %{head: head} do
    assert meta(head, "name", "description") == meta(head, "property", "og:description")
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
end
