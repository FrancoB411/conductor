defmodule Conductor.DesignValues do
  @moduledoc """
  The checks of the one theme of Conductor's screens (conductor#248).

  The theme file, `assets/css/app.css`, defines each color, radius, border and type value once, as daisyUI theme
  variables (one dark and one light theme with the same names) and in its `@theme` block. Every other stylesheet and
  every template names only these variables, the theme's color names and the Tailwind scale:

  - `literals/1` finds a literal color (`#1d232a`, `rgb(`, `oklch(` and the other color functions) or a literal length
    (`12px`, `.5rem`) in a stylesheet, and a Tailwind arbitrary value with a hex color, a color function or a length
    (`p-[13px]`; not a grid fraction such as `grid-cols-[auto_1fr]`) or a color
    of Tailwind's palette (`text-zinc-500`) in a template. It also finds a literal type or line value: a length in
    `ch` (`75ch`), a unitless `line-height` or `stroke-width` (`line-height: 1.4`, `leading-[1.4]`, `stroke-[1.6]`), and
    a `color-mix(` of two colors at a literal share (`color-mix(in srgb, var(--a) 55%, var(--b))`): that mix is a new
    color, so it goes into the theme. A mix with `transparent` is an opacity, as Tailwind's `bg-base-300/50`, and no
    literal. An SVG `stroke-width` attribute draws an icon in the units of its `viewBox`, as its path does, and is no
    theme value. In a template it reads only the `class`, `style`, `fill`,
    `stroke` and `stop-color` attributes and the `<style>` elements, so a Card number such as `#182` in a comment is no
    color.
  - A file whose first lines hold a `shortcut:` tag (`guides/architecture/validation-and-review.md`, section 6) is
    skipped: the tag names the Card that removes its literals.
  - `screens/0` reads the list of the approved screens, `test/visual/designs/README.md`, and `components/0` its list of
    the components and their story states.
  """

  @theme_file "assets/css/app.css"
  @designs "test/visual/designs"

  @hex ~r/(?<![\w&#\/-])#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})\b/
  @color_fn ~r/\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\(/
  @length ~r/(?<![\w-])-?\d*\.?\d+(?:px|rem|em|ch)\b/
  @unitless ~r/\b(?:line-height|stroke-width)\s*:\s*-?\d*\.?\d+(?![\w%.(])/
  @color_mix ~r/color-mix\((?:[^()]|\([^()]*\))*\)/
  @arbitrary ~r/[\w:-]+-\[[^\]]*(?:#[0-9a-fA-F]|\d(?:px|rem|em|ch)\b|\b(?:rgba?|hsla?|oklch|oklab)\()[^\]]*\]/
  @arbitrary_type ~r/(?<![\w-])(?:[\w-]+:)*(?:leading-\[[^\]]*\]|stroke-\[-?\d*\.?\d+\])/
  @arbitrary_mix ~r/(?<![\w-])(?:[\w-]+:)*[\w-]+-\[color-mix\([^\]]*\]/
  @palette ~r/(?<![\w-])(?:[\w-]+:)*(?:bg|text|border|fill|stroke|ring|outline|divide|from|via|to|decoration|accent|caret|shadow|placeholder)-(?:slate|gray|zinc|neutral|stone|red|orange|amber|yellow|lime|green|emerald|teal|cyan|sky|blue|indigo|violet|purple|fuchsia|pink|rose)-\d{2,3}\b/
  @attribute ~r/\b(class|style|fill|stroke|stop-color)\s*=\s*(?:"([^"]*)"|'([^']*)'|\{([^}]*)\})/s
  @style_element ~r/<style[^>]*>(.*?)<\/style>/s

  @doc "The theme file."
  def theme_file, do: @theme_file

  @doc "The folder of the approved screens."
  def designs_dir, do: @designs

  @doc """
  The stylesheets and templates that `literals/1` checks: every `.css` under `assets/css/` but the theme file, the
  templates and components of `lib/conductor_web/`, and the screens, stylesheets and stories of the design.
  """
  def files do
    [
      "assets/css/**/*.css",
      "lib/conductor_web/**/*.{ex,heex}",
      "#{@designs}/**/*.{html,css}",
      "storybook/**/*.{exs,ex}"
    ]
    |> Enum.flat_map(&Path.wildcard/1)
    |> Enum.reject(&(&1 == @theme_file or String.contains?(&1, "/out/")))
    |> Enum.sort()
  end

  @doc "Each literal value in `files`, as `{file, line, literal}`; a file with a `shortcut:` tag holds none."
  def literals(files) do
    for file <- files,
        text = File.read!(file),
        not shortcut?(text),
        {line, literal} <- literals_of(file, text) do
      {file, line, literal}
    end
  end

  @doc "The message of a failed check: one `file:line: literal` line for each literal."
  def report(literals) do
    "literal values outside #{@theme_file}:\n" <>
      Enum.map_join(literals, "\n", fn {file, line, value} -> "#{file}:#{line}: #{value}" end)
  end

  @doc "Each literal value of the text of one file: a stylesheet when `file` ends in `.css`, a template otherwise."
  def literals_of(file, text) do
    if Path.extname(file) == ".css" do
      text |> strip_comments() |> css_literals()
    else
      template_literals(text)
    end
  end

  @doc "True when the first 5 lines of `text` hold a `shortcut:` tag."
  def shortcut?(text) do
    text
    |> String.split("\n")
    |> Enum.take(5)
    |> Enum.any?(&String.contains?(&1, "shortcut: [sc-"))
  end

  @doc """
  The themes of the theme file: a map of theme name to its variables, and `"@theme"` to the variables of the `@theme`
  blocks.
  """
  def themes(text \\ File.read!(@theme_file)) do
    text = strip_comments(text)

    daisy =
      for [body] <-
            Regex.scan(
              ~r/@plugin\s+"daisyui\/packages\/bundle\/daisyui-theme"\s*\{([^}]*)\}/,
              text,
              capture: :all_but_first
            ),
          into: %{} do
        vars = variables(body)
        [_, name] = Regex.run(~r/name:\s*"([^"]+)"/, body)
        {name, vars}
      end

    tailwind =
      for [body] <-
            Regex.scan(~r/@theme\s*(?:inline\s*)?\{([^}]*)\}/, text, capture: :all_but_first),
          reduce: %{} do
        acc -> Map.merge(acc, variables(body))
      end

    Map.put(daisy, "@theme", tailwind)
  end

  @doc "The `var(--name)` names that `text` reads."
  def vars_read(text) do
    for [name] <-
          Regex.scan(~r/var\(\s*(--[\w-]+)/, strip_comments(text), capture: :all_but_first),
        uniq: true,
        do: name
  end

  @doc """
  The approved screens of `test/visual/designs/README.md`: one map for each row of its table "Screens", with
  `:screen`, `:file`, `:states`, `:card` and `:approved`; and the side doc link of its line `Side doc: <url>`.
  """
  def screens(readme \\ Path.join(@designs, "README.md")) do
    text = File.read!(readme)
    rows = for line <- String.split(text, "\n"), row = screen_row(line), do: row
    %{screens: rows, doc: side_doc(text)}
  end

  @doc """
  The components of `test/visual/designs/README.md`: one map for each row of its table "Components", with `:part`,
  `:module`, `:story` (the story file) and `:states` (the ids of its variations).
  """
  def components(readme \\ Path.join(@designs, "README.md")), do: table(readme, "## Components")

  @doc """
  The components of the pages that are not on the approved screens, such as the big cards of the start page: the rows
  of the table "Other components of the pages" of `test/visual/designs/README.md`, as `components/1` gives them
  (conductor#396). Each has its story page and its baselines, and no design to look like.
  """
  def page_components(readme \\ Path.join(@designs, "README.md")),
    do: table(readme, "## Other components of the pages")

  @doc """
  The parts of the Engineers panel (conductor#453): the rows of the table "Components of the Engineers panel" of
  `test/visual/designs/README.md`, as `components/1` gives them. Their design is the approved mockup
  `progress-lanes.html`, which the Owner compares with their story pages.
  """
  def lane_components(readme \\ Path.join(@designs, "README.md")),
    do: table(readme, "## Components of the Engineers panel")

  @doc """
  The parts of the Performance tray (conductor#582): the rows of the table "Components of the Performance tray" of
  `test/visual/designs/README.md`, as `components/1` gives them. Their design is item 8 of the approved mockup
  `progress-motion.html`, which the Owner compares with their story pages.
  """
  def performance_components(readme \\ Path.join(@designs, "README.md")),
    do: table(readme, "## Components of the Performance tray")

  @doc """
  Every story of `test/visual/designs/README.md`: `components/1`, `page_components/1`, `lane_components/1`, then
  `performance_components/1`.
  """
  def stories(readme \\ Path.join(@designs, "README.md")),
    do:
      components(readme) ++
        page_components(readme) ++ lane_components(readme) ++ performance_components(readme)

  defp table(readme, heading) do
    case readme |> File.read!() |> String.split(heading <> "\n", parts: 2) do
      [_, section] ->
        section
        |> String.split("\n## ", parts: 2)
        |> hd()
        |> String.split("\n")
        |> Enum.flat_map(&component_row/1)

      [_] ->
        []
    end
  end

  defp component_row(line) do
    case Regex.run(~r/^\| ([^|]+) \| `([\w.]+)` \| `([^`]+)` \| ([^|]+) \|\s*\z/, line) do
      [_, part, module, story, states] ->
        [
          %{
            part: String.trim(part),
            module: Module.concat([module]),
            story: story,
            states: list(states)
          }
        ]

      nil ->
        []
    end
  end

  # The number of the Card of a row, such as 182 for `conductor#182`; nil for a screen that no Card builds yet.
  defp card_number(card) do
    case Regex.run(~r/#(\d+)/, card) do
      [_match, number] -> String.to_integer(number)
      nil -> nil
    end
  end

  defp screen_row("| " <> _ = line) do
    case cells(line) do
      [screen, "`" <> _ = file, states, card, approved] ->
        %{
          screen: screen,
          file: String.trim(file, "`"),
          states: list(states),
          card: card_number(card),
          approved: approved
        }

      _other ->
        nil
    end
  end

  defp screen_row(_line), do: nil

  defp side_doc(text) do
    case Regex.run(~r/^Side doc: (\S+)/m, text) do
      [_, url] -> url
      nil -> nil
    end
  end

  defp list(text), do: text |> String.split(",") |> Enum.map(&String.trim/1)

  # Classes that only show or hide a part, or set its display: a story shows a part that a screen hides on a narrow
  # screen until a button opens it.
  @display ~w(hidden flex block inline-flex grid lg:flex lg:hidden sm:inline-flex)

  @doc """
  The part that a Storybook iframe page draws: the tag and the classes of the first element of its story box, or nil
  when the state draws nothing.
  """
  def story_part(html) do
    part = html |> LazyHTML.from_document() |> LazyHTML.query("[data-phx-main] > div > *")

    case LazyHTML.tag(part) do
      [] -> nil
      [tag | _] -> {tag, classes(List.first(LazyHTML.attribute(part, "class")))}
    end
  end

  @doc """
  True when a part, `{tag, classes}`, looks as an element of the screens: an element of the same tag holds each of its
  classes, but the classes that only show or hide it.
  """
  def on_screens?({tag, classes}, screens_html) do
    wanted = MapSet.difference(classes, MapSet.new(@display))

    Enum.any?(screens_html, fn html ->
      nodes = html |> LazyHTML.from_document() |> LazyHTML.query(tag <> "[class]")

      nodes
      |> LazyHTML.attribute("class")
      |> Enum.any?(&MapSet.subset?(wanted, classes(&1)))
    end)
  end

  defp classes(nil), do: MapSet.new()
  defp classes(text), do: text |> String.split() |> MapSet.new()

  @doc "The width and the height of a PNG picture, from its header."
  def png_size(<<0x89, "PNG", _::binary-size(12), width::32, height::32, _::binary>>),
    do: {width, height}

  @doc "The values of `data-state` in a screen's HTML, in their order."
  def states(html) do
    for [state] <- Regex.scan(~r/data-state="([\w-]+)"/, html, capture: :all_but_first),
        uniq: true,
        do: state
  end

  defp cells(line) do
    line |> String.trim() |> String.trim("|") |> String.split("|") |> Enum.map(&String.trim/1)
  end

  defp variables(body) do
    for [name, value] <- Regex.scan(~r/(--[\w-]+)\s*:\s*([^;]+);/, body, capture: :all_but_first),
        into: %{},
        do: {name, String.trim(value)}
  end

  defp css_literals(text) do
    text
    |> String.split("\n")
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {line, number} -> line_literals(line, number) end)
  end

  # an @import, @source or @plugin line names a path, not a value
  defp line_literals(line, number) do
    if line =~ ~r/^\s*@(import|source|plugin)\b/,
      do: [],
      else: for(match <- style_literals(line), do: {number, match})
  end

  defp template_literals(text) do
    lines = line_starts(text)
    Enum.sort(attribute_literals_of(text, lines) ++ style_element_literals(text, lines))
  end

  defp attribute_literals_of(text, lines) do
    for [{start, length}, {name_start, name_length} | groups] <-
          Regex.scan(@attribute, text, return: :index),
        match <-
          attribute_literals(binary_part(text, name_start, name_length), value_of(text, groups)),
        do: {line_of(lines, start + length - 1), match}
  end

  defp style_element_literals(text, lines) do
    for [_, {start, length}] <- Regex.scan(@style_element, text, return: :index),
        {offset, match} <- css_literals(binary_part(text, start, length)),
        do: {line_of(lines, start) + offset - 1, match}
  end

  defp value_of(text, groups) do
    Enum.find_value(groups, fn
      {-1, _} -> nil
      {start, length} -> binary_part(text, start, length)
    end) || ""
  end

  defp attribute_literals("class", value), do: class_literals(value)
  defp attribute_literals(_style, value), do: style_literals(value)

  defp class_literals(value) do
    mixes = for [match] <- Regex.scan(@arbitrary_mix, value), color_mix?(match), do: match

    for(
      regex <- [@arbitrary, @palette, @arbitrary_type],
      [match | _] <- Regex.scan(regex, value),
      do: match
    ) ++
      mixes
  end

  defp style_literals(value) do
    mixes = for [match] <- Regex.scan(@color_mix, value), color_mix?(match), do: match

    for(
      regex <- [@hex, @color_fn, @length, @unitless],
      [match | _] <- Regex.scan(regex, value),
      do: match
    ) ++
      mixes
  end

  # A mix of two colors at a literal share; a mix with transparent is an opacity.
  defp color_mix?(mix), do: mix =~ ~r/\d%/ and not (mix =~ ~r/\btransparent\b/)

  defp line_starts(text) do
    [0 | for({pos, _} <- Regex.scan(~r/\n/, text, return: :index) |> List.flatten(), do: pos + 1)]
  end

  defp line_of(starts, offset), do: Enum.count(starts, &(&1 <= offset))

  defp strip_comments(text) do
    # keep the line count: a comment becomes as many newlines as it held
    Regex.replace(~r/\/\*.*?\*\//s, text, fn comment ->
      String.duplicate("\n", count_newlines(comment))
    end)
  end

  defp count_newlines(text), do: text |> String.graphemes() |> Enum.count(&(&1 == "\n"))
end
