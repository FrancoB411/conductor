defmodule ConductorWeb.LandingPageTest do
  # conductor#420: the preview card of the public landing page comes from the landing assigns, and each of its URLs
  # starts with the one public base URL of the config, `:public_url`. The app's landing page has no preview card.
  use ExUnit.Case, async: false

  alias ConductorWeb.LandingPage

  setup do
    before = Application.fetch_env!(:conductor, :public_url)
    on_exit(fn -> Application.put_env(:conductor, :public_url, before) end)
  end

  test "each URL of the preview card takes the config value" do
    Application.put_env(:conductor, :public_url, "https://example.test")
    preview = Keyword.fetch!(LandingPage.public_assigns(), :preview)

    assert preview.url == "https://example.test/"
    assert preview.image == "https://example.test/images/share.png"
  end

  test "the public page keeps the other assigns of the landing page, with its Docs at /docs/" do
    assert Keyword.delete(LandingPage.public_assigns(), :preview) == LandingPage.assigns("/docs/")
  end

  test "the app's landing assigns hold no preview card" do
    refute Keyword.has_key?(LandingPage.assigns("/docs/index.html"), :preview)
  end
end
