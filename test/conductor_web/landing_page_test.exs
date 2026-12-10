defmodule ConductorWeb.LandingPageTest do
  # conductor#420: the preview card of the public landing page comes from the landing assigns, and each of its URLs
  # starts with the one public base URL of the config, `:public_url`. The app's landing page has no preview card.
  # conductor#440: the image of the card is the repo's square avatar, the wing alone, and the root layout asks a chat
  # app for the card of a square image. The wide share image of conductor#420 is gone.
  use ExUnit.Case, async: false

  alias Conductor.BuiltSite
  alias ConductorWeb.{LandingPage, Layouts, PageHTML}

  @avatar Path.expand("../../priv/static/images/avatar.png", __DIR__)

  setup do
    before = Application.fetch_env!(:conductor, :public_url)
    on_exit(fn -> Application.put_env(:conductor, :public_url, before) end)
  end

  test "each URL of the preview card takes the config value" do
    Application.put_env(:conductor, :public_url, "https://example.test")
    preview = Keyword.fetch!(LandingPage.public_assigns(), :preview)

    assert preview.url == "https://example.test/"
    assert preview.image == "https://example.test/images/avatar.png"
  end

  test "the preview card shows the avatar at its own size, with an alt text of the wing only" do
    preview = Keyword.fetch!(LandingPage.public_assigns(), :preview)

    assert URI.parse(preview.image).path == "/images/avatar.png"

    assert <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _len::32, "IHDR", width::32, height::32,
             _rest::binary>> = File.read!(@avatar)

    assert {preview.image_width, preview.image_height} == {width, height}
    assert {width, height} == {1024, 1024}

    assert preview.image_alt == "The Conductor wing, green on a dark background"
    refute preview.image_alt =~ preview.description
  end

  test "the root layout asks a chat app for the card of a square image" do
    html =
      Phoenix.Template.render_to_string(PageHTML, "home", "html", [
        {:layout, {Layouts, "root"}} | LandingPage.public_assigns()
      ])

    assert html |> LazyHTML.from_document() |> BuiltSite.meta("name", "twitter:card") == "summary"
  end

  test "the wide share image of conductor#420 is gone, and no file names it" do
    # This test names the files, so the search skips this file.
    files = [
      "priv/static/images/share.png",
      "priv/static/images/share.svg",
      "test/visual/share_image.mjs",
      "test/conductor_web/share_image_test.exs"
    ]

    assert Enum.filter(files, &File.exists?/1) == []

    patterns = Enum.flat_map(files, &["-e", Path.basename(&1)])

    {named, _status} =
      System.cmd(
        "git",
        ["grep", "-l", "-F" | patterns] ++ ["--", ".", ":!#{Path.relative_to_cwd(__ENV__.file)}"]
      )

    assert named == ""
  end

  test "the public page keeps the other assigns of the landing page, with its Docs at /docs/" do
    assert Keyword.delete(LandingPage.public_assigns(), :preview) == LandingPage.assigns("/docs/")
  end

  test "the app's landing assigns hold no preview card" do
    refute Keyword.has_key?(LandingPage.assigns("/docs/index.html"), :preview)
  end
end
