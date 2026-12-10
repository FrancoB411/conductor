defmodule ConductorWeb.ShareImageTest do
  # conductor#420: priv/static/images/share.svg, the source of the share image, draws the logo lockup of the top bar
  # (ConductorWeb.ScreenComponents.top_bar/1) with its values, zoomed 4 times: the same wing paths as wing_mark/1, the
  # same sizes, gap and padding as its Tailwind classes, and the colors of the dark theme of assets/css/app.css. So the
  # share image cannot drift from the logo. A last test reads the ink of share.png, over the hero picture: the lockup
  # and each tagline line center on the picture, and all of it stays in the center square that WhatsApp crops to.
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias ConductorWeb.ScreenComponents

  @share Path.expand("../../priv/static/images/share.svg", __DIR__)
  @css Path.expand("../../assets/css/app.css", __DIR__)
  @png Path.expand("../../priv/static/images/share.png", __DIR__)

  # The Tailwind v4 classes of the lockup, in CSS pixels: --spacing is 0.25rem, and text-2xl is 1.5rem.
  @px %{
    "gap-1" => "4px",
    "h-8" => "32px",
    "w-9" => "36px",
    "pb-0.5" => "2px",
    "text-2xl" => "24px"
  }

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

  test "the lockup has the sizes, the gap, the padding and the style of the top bar, zoomed 4 times",
       %{
         share: share,
         top_bar: top_bar,
         dark: dark
       } do
    link = classes(top_bar, "#top-bar a")
    mark = classes(top_bar, "#top-bar a svg")
    word = classes(top_bar, "#top-bar a span")

    for class <- ~w(flex items-end gap-1), do: assert(class in link)
    for class <- ~w(h-8 w-9 text-accent), do: assert(class in mark)

    for class <- ~w(pb-0.5 text-2xl font-semibold italic leading-none tracking-tight text-accent),
        do: assert(class in word)

    lockup = style(share, "#lockup")
    assert lockup["zoom"] == "4"
    assert lockup["display"] == "flex"
    assert lockup["align-items"] == "flex-end"
    assert lockup["gap"] == @px["gap-1"]
    assert lockup["color"] == dark["--color-accent"]

    assert style(share, "#mark")["height"] == @px["h-8"]
    assert style(share, "#mark")["width"] == @px["w-9"]

    shared = style(share, "#word")
    assert shared["padding-bottom"] == @px["pb-0.5"]
    assert shared["font-size"] == @px["text-2xl"]
    assert shared["font-weight"] == "600"
    assert shared["font-style"] == "italic"
    assert shared["line-height"] == "1"
    # tracking-tight of Tailwind v4.
    assert shared["letter-spacing"] == "-0.025em"

    assert style(share, "#tagline")["color"] == dark["--muted"]
  end

  # The Owner reads the picture, not its boxes: the italic word overhangs to the right, and the wing has an empty left
  # edge. So the test reads the ink of share.png: the pixels in the accent green of the lockup or the muted grey of the
  # tagline, and not the hero picture behind them. Each band of rows with ink is one line: the lockup, then the two
  # lines of the tagline.
  test "the ink of the lockup and of each tagline line centers on the picture, in the center square",
       %{dark: dark} do
    {1200, 630, pixels} = decode_png(File.read!(@png))
    bands = ink_bands(pixels, 1200, [rgb(dark["--color-accent"]), rgb(dark["--muted"])])

    assert length(bands) == 3, "share.png has #{length(bands)} lines of ink, not 3"

    for {name, {_top, _bottom, left, right}} <-
          Enum.zip(["the lockup", "tagline line 1", "tagline line 2"], bands) do
      center = (left + right) / 2
      assert abs(center - 600) <= 1, "the ink of #{name} centers on x = #{center}, not 600"
      # WhatsApp crops the preview to the center 630 x 630 square: x from 285 to 915.
      assert left >= 285 and right <= 915,
             "the ink of #{name} leaves the center square: #{left} to #{right}"
    end

    {top, _, _, _} = List.first(bands)
    {_, bottom, _, _} = List.last(bands)

    assert abs((top + bottom) / 2 - 315) <= 1,
           "the ink centers on y = #{(top + bottom) / 2}, not 315"
  end

  # The top, bottom, left and right edges of the ink of each band of rows with ink, from the top. A pixel is ink when
  # each of its red, green and blue is within 24 of one of the `colors`, the accent green first: the antialiased edge
  # of a glyph of the tagline and the lines of the hero behind the overlay stay further off.
  defp ink_bands(rows, width, colors) do
    rows
    |> Enum.with_index()
    |> Enum.map(fn {row, y} -> {y, ink_edges(row, width, colors)} end)
    |> Enum.chunk_by(fn {_y, edges} -> edges == nil end)
    |> Enum.reject(fn [{_y, edges} | _] -> edges == nil end)
    |> Enum.map(&band_edges/1)
  end

  defp band_edges(band) do
    {ys, edges} = Enum.unzip(band)
    {lefts, rights} = Enum.unzip(edges)
    {List.first(ys), List.last(ys), Enum.min(lefts), Enum.max(rights)}
  end

  defp ink_edges(row, width, colors) do
    ink = for x <- 0..(width - 1), ink?(binary_part(row, x * 3, 3), colors), do: x
    if ink == [], do: nil, else: {List.first(ink), List.last(ink)}
  end

  # The green of the lockup also counts at the thin, antialiased tips of the wing, where it mixes with the dark: a pixel
  # whose green stands 40 above its blue. The hero behind is grey and blue, and has no such pixel.
  defp ink?(<<r, g, b>> = pixel, [{_, ag, ab} = accent | colors]) do
    (g > 100 and g - b >= 40 and ag - ab >= 40) or near?(pixel, accent) or
      Enum.any?(colors, &near?(<<r, g, b>>, &1))
  end

  defp near?(<<r, g, b>>, {cr, cg, cb}),
    do: abs(r - cr) <= 24 and abs(g - cg) <= 24 and abs(b - cb) <= 24

  defp rgb("#" <> <<r::binary-2, g::binary-2, b::binary-2>>),
    do: {String.to_integer(r, 16), String.to_integer(g, 16), String.to_integer(b, 16)}

  # The rows of an 8-bit RGB PNG, each a binary of width * 3 bytes: the PNG of Playwright's screenshot.
  defp decode_png(<<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, chunks::binary>>) do
    {header, data} = read_chunks(chunks, nil, [])
    <<width::32, height::32, 8, 2, 0, 0, 0>> = header
    stride = width * 3
    raw = :zlib.uncompress(data)

    {rows, _previous} =
      Enum.map_reduce(0..(height - 1), :binary.copy(<<0>>, stride), fn y, previous ->
        <<filter, line::binary-size(^stride)>> = binary_part(raw, y * (stride + 1), stride + 1)
        row = unfilter(filter, line, previous)
        {row, row}
      end)

    {width, height, rows}
  end

  defp read_chunks(
         <<length::32, type::binary-4, data::binary-size(length), _crc::32, rest::binary>>,
         header,
         idat
       ) do
    case type do
      "IHDR" -> read_chunks(rest, data, idat)
      "IDAT" -> read_chunks(rest, header, [idat, data])
      "IEND" -> {header, IO.iodata_to_binary(idat)}
      _other -> read_chunks(rest, header, idat)
    end
  end

  # PNG row filters: each byte adds its predictor from the byte to its left (a), above (b) and above-left (c).
  defp unfilter(filter, line, previous) do
    size = byte_size(line)
    out = :array.new(size, default: 0)

    out =
      Enum.reduce(0..(size - 1), out, fn i, out ->
        x = :binary.at(line, i)
        a = if i >= 3, do: :array.get(i - 3, out), else: 0
        b = :binary.at(previous, i)
        c = if i >= 3, do: :binary.at(previous, i - 3), else: 0
        :array.set(i, rem(x + predict(filter, a, b, c), 256), out)
      end)

    out |> :array.to_list() |> :binary.list_to_bin()
  end

  defp predict(0, _a, _b, _c), do: 0
  defp predict(1, a, _b, _c), do: a
  defp predict(2, _a, b, _c), do: b
  defp predict(3, a, b, _c), do: div(a + b, 2)

  defp predict(4, a, b, c) do
    p = a + b - c
    {pa, pb, pc} = {abs(p - a), abs(p - b), abs(p - c)}

    cond do
      pa <= pb and pa <= pc -> a
      pb <= pc -> b
      true -> c
    end
  end

  defp classes(html, selector) do
    [class] = html |> LazyHTML.query(selector) |> LazyHTML.attribute("class")
    String.split(class)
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
