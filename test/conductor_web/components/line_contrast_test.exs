defmodule ConductorWeb.Components.LineContrastTest do
  # The two rules of conductor#721. The line color (`--line` of `assets/css/app.css`) passes the WCAG 1.4.11 floor of
  # 3:1 for the edge of a control against the page (`base-200`), and in the light theme also against a card
  # (`base-100`). An outline button takes its border from daisyUI's `btn-outline`, which draws it in the color of the
  # text: no template, story or screen design gives such a button a border color of its own.
  use ExUnit.Case, async: true

  alias ConductorWeb.BarColors

  @themes Conductor.DesignValues.themes()
  @floor 3.0

  # A card of the dark theme is no case: the Card leaves the dark line as it is.
  for {theme, name, behind} <- [
        {"dark", "page", "base-200"},
        {"light", "page", "base-200"},
        {"light", "card", "base-100"}
      ] do
    @tag theme: theme, behind: behind
    test "the line of the #{theme} theme passes 3:1 against the #{name}",
         %{theme: theme, behind: behind} do
      line = BarColors.color(@themes, theme, "line")
      ratio = BarColors.contrast(line, BarColors.color(@themes, theme, behind))
      assert ratio >= @floor, "#{line} is #{Float.round(ratio, 2)}:1 against #{behind}"
    end
  end

  test "the test finds a line below the floor: the light line before conductor#721" do
    assert BarColors.contrast("#c4cdd5", BarColors.color(@themes, "light", "base-100")) < @floor
  end

  @files Enum.flat_map(
           [
             "lib/conductor_web/**/*.{ex,heex}",
             "storybook/**/*.exs",
             "test/visual/designs/*.html"
           ],
           &Path.wildcard/1
         )

  test "no outline button of a template, a story or a design has a border color of its own" do
    buttons = for file <- @files, class <- outline_buttons(File.read!(file)), do: {file, class}
    files = Enum.map(buttons, &elem(&1, 0))

    for file <- [
          "lib/conductor_web/controllers/page_html/home.html.heex",
          "storybook/screen/new_tab.story.exs",
          "test/visual/designs/landing.html"
        ],
        do: assert(file in files, "the check reads no outline button in #{file}")

    assert Enum.filter(buttons, fn {_file, class} -> border_colors(class) != [] end) == []
  end

  test "the check finds a border color in each form of a class, and no border width or style" do
    text = """
    <a class="btn-outline border-line px-5">
    <a class={["btn btn-outline", @on && "hover:border-accent/50"]}>
    class: "btn-outline border-t-base-300"
    <a class="btn-outline border-2 border-b border-dashed">
    <a class="badge-outline border-line">
    """

    assert text |> outline_buttons() |> Enum.map(&border_colors/1) ==
             [["border-line"], ["hover:border-accent/50"], ["border-t-base-300"], []]
  end

  # The class of each outline button of a text: a class attribute, or the `class:` of a story.
  defp outline_buttons(text) do
    for [class] <- Regex.scan(~r/class(?:=|:\s*)(?:"[^"]*"|\{[^}]*\})/, text),
        class =~ ~r/\bbtn-outline\b/,
        do: class
  end

  defp border_colors(class) do
    for word <- String.split(class, ~r/[\s"{}\[\],]+/), border_color?(word), do: word
  end

  # A border class whose last part is a color name of the theme or one of Tailwind's own words for a color.
  defp border_color?(word) do
    case Regex.run(~r/(?:^|:)border-(?:[xytrblse]-)?([a-z][\w-]*)(?:\/\d+)?\z/, word) do
      [_, name] -> name in color_names()
      nil -> false
    end
  end

  defp color_names do
    names =
      for theme <- ["light", "@theme"], "--color-" <> name <- Map.keys(@themes[theme]), do: name

    names ++ ~w(transparent current inherit black white)
  end
end
