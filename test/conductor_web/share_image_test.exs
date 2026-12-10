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
  @png Path.expand("../../priv/static/images/share.png", __DIR__)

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

  # The Owner reads the picture, not its boxes: the italic word overhangs to the right, and the wing leans right. So
  # the test reads the ink of share.png, the pixels that are not the black background. Each band of rows with ink is
  # one line: the wing, the word and the tagline. The ink of each line centers on the middle of the frame, x = 600.
  test "the ink of the wing, the word and the tagline centers on the frame" do
    {1200, 630, pixels} = decode_png(File.read!(@png))
    bands = ink_bands(pixels, 1200)

    assert length(bands) == 3, "share.png has #{length(bands)} lines of ink, not 3"

    for {name, {left, right}} <- Enum.zip(~w(wing word tagline), bands) do
      center = (left + right) / 2
      assert abs(center - 600) <= 1, "the ink of the #{name} centers on x = #{center}, not 600"
    end
  end

  # The left and right edges of the ink of each band of rows with ink, from the top. A pixel is ink when its red, green
  # and blue sum to more than 150: the antialiased edge of a glyph on black stays below it.
  defp ink_bands(rows, width) do
    rows
    |> Enum.map(fn row -> ink_edges(row, width) end)
    |> Enum.chunk_by(&is_nil/1)
    |> Enum.reject(&(hd(&1) == nil))
    |> Enum.map(fn band ->
      {band |> Enum.map(&elem(&1, 0)) |> Enum.min(), band |> Enum.map(&elem(&1, 1)) |> Enum.max()}
    end)
  end

  defp ink_edges(row, width) do
    ink = for x <- 0..(width - 1), ink?(binary_part(row, x * 3, 3)), do: x
    if ink == [], do: nil, else: {List.first(ink), List.last(ink)}
  end

  defp ink?(<<r, g, b>>), do: r + g + b > 150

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
