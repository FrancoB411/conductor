defmodule ConductorWeb.LandingLinksTest do
  # conductor#375: the GitHub URL of the landing page is one config value, `:github_url` of `config/config.exs`. A
  # change of that value changes each GitHub link of the page, and the page holds no other GitHub address.
  use ConductorWeb.ConnCase, async: false

  setup do
    before = Application.fetch_env!(:conductor, :github_url)
    on_exit(fn -> Application.put_env(:conductor, :github_url, before) end)
    %{before: before}
  end

  test "each GitHub link of the landing page takes the config value", %{
    conn: conn,
    before: before
  } do
    Application.put_env(:conductor, :github_url, "https://github.com/example/other")
    html = conn |> get("/landing") |> html_response(200)

    hrefs =
      html
      |> LazyHTML.from_document()
      |> LazyHTML.query("a[href*='github']")
      |> Enum.flat_map(&LazyHTML.attribute(&1, "href"))

    assert hrefs == ["https://github.com/example/other", "https://github.com/example/other"]
    refute html =~ before
  end
end
