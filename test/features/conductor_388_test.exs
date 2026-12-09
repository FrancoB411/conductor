defmodule Conductor.Features.Conductor388Test do
  # dendral/conductor#388: the repo keeps Conductor's square avatar next to the favicon. The test reads both SVGs and
  # checks that the avatar draws the five wing paths of the favicon in the same two colors, and reads the size of the
  # PNG from its IHDR chunk.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-388.feature"

  @static Path.expand("../../priv/static", __DIR__)

  # Scenario: The avatar files exist and match the favicon

  defgiven ~r/^the favicon priv\/static\/favicon.svg\z/, _, _ do
    {:ok, %{favicon: read_svg("favicon.svg")}}
  end

  defwhen ~r/^a reader opens priv\/static\/images\/avatar.svg and priv\/static\/images\/avatar.png\z/,
          _,
          _ do
    {:ok,
     %{
       avatar: read_svg("images/avatar.svg"),
       png: File.read!(Path.join(@static, "images/avatar.png"))
     }}
  end

  defthen ~r/^avatar.svg holds the same five wing paths and colors as the favicon, centered on a square of #222731\z/,
          _,
          %{favicon: favicon, avatar: avatar} do
    assert length(paths(avatar)) == 5
    assert paths(avatar) == paths(favicon)
    assert fill(avatar, "g") == fill(favicon, "g")
    assert fill(avatar, "rect") == fill(favicon, "rect")
    assert fill(avatar, "rect") == "#222731"

    # The square: the box and its rect have equal sides, and the rect has no rounded corners.
    [_, _, w, h] = avatar |> attr("svg", "viewBox") |> String.split()
    assert w == h
    assert attr(avatar, "rect", "width") == w
    assert attr(avatar, "rect", "height") == h
    assert attr(avatar, "rect", "rx") == nil

    # The wing box of the favicon is 37 x 32; the transform moves its center, (18.5, 15.5), to the center of the square.
    center = String.to_integer(w) / 2

    assert attr(avatar, "g", "transform") =~
             ~r/^translate\(#{trunc(center)} #{trunc(center)}\) .* translate\(-18\.5 -15\.5\)\z/

    :ok
  end

  defthen ~r/^avatar.png is 1024 by 1024 pixels, rendered from avatar.svg\z/, _, %{png: png} do
    assert <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _len::32, "IHDR", width::32, height::32,
             _rest::binary>> = png

    assert {width, height} == {1024, 1024}
    :ok
  end

  defp read_svg(name), do: @static |> Path.join(name) |> File.read!() |> LazyHTML.from_fragment()

  defp paths(svg), do: svg |> LazyHTML.query("path") |> LazyHTML.attribute("d")

  defp fill(svg, selector), do: attr(svg, selector, "fill")

  defp attr(svg, selector, name) do
    case svg |> LazyHTML.query(selector) |> LazyHTML.attribute(name) do
      [value] -> value
      [] -> nil
    end
  end
end
