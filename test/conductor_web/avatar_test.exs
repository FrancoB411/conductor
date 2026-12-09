defmodule ConductorWeb.AvatarTest do
  # conductor#388: priv/static/images/avatar.svg is the square avatar of the Gitea and GitHub repos, byte for byte.
  # The static paths already serve images/, so the avatar needs no static path of its own.
  use ExUnit.Case, async: true

  @static Path.expand("../../priv/static", __DIR__)

  @avatar ~s|<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 40 40"><rect width="40" height="40" fill="#222731"/><g fill="#a7e791" transform="translate(20 20) scale(0.82) translate(-18.5 -15.5)"><path d="M 2 27 C 11 25 17 5 35 4 C 30 7 24 10 19 15 C 12 22 7 27 2 27 Z"/><path d="M 5 27 C 13 24 21 10 34 9 C 30 12 25 14 19 19 C 13 24 8 27 5 27 Z"/><path d="M 8 27 C 16 24 22 14 32 14 C 28 16 23 19 19 22 C 14 25 10 27 8 27 Z"/><path d="M 11 27 C 18 24 22 19 29 19 C 25 21 21 23 18 25 C 15 26 13 27 11 27 Z"/><path d="M 15 27 C 19 26 22 24 26 23 C 23 26 19 27 15 27 Z"/></g></svg>\n|

  test "avatar.svg is the avatar source byte for byte" do
    assert File.read!(Path.join(@static, "images/avatar.svg")) == @avatar
  end

  test "the static paths serve the avatar through images/ and name no avatar file" do
    assert "images" in ConductorWeb.static_paths()
    refute Enum.any?(ConductorWeb.static_paths(), &(&1 =~ "avatar"))
  end
end
