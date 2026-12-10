defmodule ConductorWeb.ShareImageTest do
  # conductor#420: priv/static/images/share.svg, the source of the share image, draws the logo of the top bar
  # (ConductorWeb.ScreenComponents.top_bar/1): the same wing paths as wing_mark/1, and the word in the logo style, in
  # the colors of the dark theme of assets/css/app.css. So the share image cannot drift from the logo.
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias ConductorWeb.ScreenComponents

  @share Path.expand("../../priv/static/images/share.svg", __DIR__)
  @css Path.expand("../../assets/css/app.css", __DIR__)

  setup_all do
    assigns = %{}

    top_bar =
      rendered_to_string(~H"""
      <ScreenComponents.top_bar home="/" menu={:none} />
      """)

    %{
      share: @share |> File.read!() |> LazyHTML.from_fragment(),
      top_bar: LazyHTML.from_fragment(top_bar),
      dark: dark_theme()
    }
  end

  test "the share image draws the wing paths of the wing mark", %{share: share, top_bar: top_bar} do
    assert paths(share, "#mark path") == paths(top_bar, "#top-bar a svg path")
    assert length(paths(share, "#mark path")) == 5
  end

  test "the word has the logo style of the top bar, in the accent green of the wing", %{
    share: share,
    top_bar: top_bar,
    dark: dark
  } do
    [logo_word] = top_bar |> LazyHTML.query("#top-bar a span") |> LazyHTML.attribute("class")
    logo = String.split(logo_word)

    for class <- ~w(font-semibold italic tracking-tight text-accent leading-none),
        do: assert(class in logo)

    word = style(share, "#word")
    assert word["font-weight"] == "600"
    assert word["font-style"] == "italic"
    # tracking-tight of Tailwind v4.
    assert word["letter-spacing"] == "-0.025em"
    assert word["line-height"] == "1"
    assert style(share, "#lockup")["color"] == dark["--color-accent"]
    assert style(share, "#tagline")["color"] == dark["--muted"]
  end

  defp paths(html, selector) do
    html
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute("d")
    |> Enum.map(&String.replace(&1, " ", ""))
  end

  defp style(html, selector) do
    [style] = html |> LazyHTML.query(selector) |> LazyHTML.attribute("style")

    for rule <- String.split(style, ";", trim: true), into: %{} do
      [key, value] = rule |> String.split(":", parts: 2) |> Enum.map(&String.trim/1)
      {key, value}
    end
  end

  # The values of the theme "dark" of app.css, the landing page's graphite theme.
  defp dark_theme do
    [_, block] = Regex.run(~r/name: "dark";(.*?)\}/s, File.read!(@css))

    for [_, key, value] <- Regex.scan(~r/(--[\w-]+):\s*([^;]+);/, block),
        into: %{},
        do: {key, value}
  end
end
