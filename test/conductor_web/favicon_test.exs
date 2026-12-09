defmodule ConductorWeb.FaviconTest do
  # conductor#370: priv/static/favicon.svg is the icon of conductor.dendral.net, byte for byte, and icon.svg, the icon
  # that each page links, is that icon with only the rule of its light version added. So the two never drift apart.
  use ExUnit.Case, async: true

  @static Path.expand("../../priv/static", __DIR__)

  # The dark icon, as conductor.dendral.net serves it at /favicon.svg.
  @dark ~s(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 37 32"><rect width="37" height="32" rx="7" fill="#222731"/><g fill="#a7e791"><path d="M 2 27 C 11 25 17 5 35 4 C 30 7 24 10 19 15 C 12 22 7 27 2 27 Z"/><path d="M 5 27 C 13 24 21 10 34 9 C 30 12 25 14 19 19 C 13 24 8 27 5 27 Z"/><path d="M 8 27 C 16 24 22 14 32 14 C 28 16 23 19 19 22 C 14 25 10 27 8 27 Z"/><path d="M 11 27 C 18 24 22 19 29 19 C 25 21 21 23 18 25 C 15 26 13 27 11 27 Z"/><path d="M 15 27 C 19 26 22 24 26 23 C 23 26 19 27 15 27 Z"/></g></svg>\n)

  # The light version: the light base-200 box and the light accent green.
  @light "<style>@media (prefers-color-scheme: light) { rect { fill: #f3f5f7 } g { fill: #3f9b2e } }</style>"

  test "favicon.svg holds the dark icon of conductor.dendral.net byte for byte" do
    assert File.read!(Path.join(@static, "favicon.svg")) == @dark
  end

  test "icon.svg is the dark icon with only the rule of its light version" do
    assert File.read!(Path.join(@static, "icon.svg")) ==
             String.replace(@dark, ~s(viewBox="0 0 37 32">), ~s(viewBox="0 0 37 32">) <> @light)
  end

  # conductor#388: the avatar work leaves the raster favicons of conductor#370 unchanged.
  test "favicon.ico and apple-touch-icon.png keep their bytes" do
    assert sha256("favicon.ico") ==
             "fb9e6d217dd4120190c72243c8726af9e1452675ebce261085470240f2b79b7f"

    assert sha256("apple-touch-icon.png") ==
             "6d793ba6dae6d6aa1bd37e0279308b373b19fcbb097d96f8741bca51f7bde403"
  end

  defp sha256(name) do
    :sha256 |> :crypto.hash(File.read!(Path.join(@static, name))) |> Base.encode16(case: :lower)
  end
end
