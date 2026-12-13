defmodule Conductor.Architecture.ThemeValuesTest do
  @moduledoc """
  The literal-value check of the one theme (conductor#248; test/support/design_values.ex): no stylesheet, template or
  screen design but `assets/css/app.css` holds a literal color or length. Each case below proves that the check finds
  one kind of literal, or that it skips one kind of text that is no literal, so an empty result means "no literal" and
  not "the check reads nothing". The last cases prove the readers of the theme and of the design list.
  """

  use ExUnit.Case, async: true

  alias Conductor.DesignValues

  test "no stylesheet or template of Conductor holds a literal value outside the theme file" do
    files = DesignValues.files()
    assert files != []
    refute DesignValues.theme_file() in files

    literals = DesignValues.literals(files)
    assert literals == [], DesignValues.report(literals)
  end

  describe "a stylesheet" do
    test "a hex color is a literal, at its line" do
      css = ".a { color: var(--color-primary); }\n.b { color: #1d232a; }\n.c { color: #FFF; }"
      assert DesignValues.literals_of("x.css", css) == [{2, "#1d232a"}, {3, "#FFF"}]
    end

    test "each color function is a literal" do
      css = """
      .a { color: rgb(0 0 0); }
      .b { color: rgba(0, 0, 0, .5); }
      .c { color: hsl(0 0% 0%); }
      .d { color: oklch(70% 0.1 150); }
      .e { color: color-mix(in oklab, var(--color-base-100) 50%, transparent); }
      """

      # color-mix( of theme variables mixes no literal color: it is no color function of its own.
      assert DesignValues.literals_of("x.css", css) ==
               [{1, "rgb("}, {2, "rgba("}, {3, "hsl("}, {4, "oklch("}]
    end

    test "a length in px, rem, em or ch is a literal; a unitless number and a percentage are not" do
      css =
        ".a { margin: 12px; padding: .5rem; gap: 1.25em; max-width: 75ch; flex: 1.5; width: 100%; z-index: 10; }"

      assert Enum.map(DesignValues.literals_of("x.css", css), &elem(&1, 1)) == [
               "12px",
               ".5rem",
               "1.25em",
               "75ch"
             ]
    end

    test "a unitless line-height or stroke-width is a literal type or line value; a theme value is not" do
      css = """
      .a { line-height: 1.4; }
      .b { stroke-width: 1.5; }
      .c { line-height: --theme(--leading-label); stroke-width: var(--stroke-width-thin); }
      """

      assert DesignValues.literals_of("x.css", css) ==
               [{1, "line-height: 1.4"}, {2, "stroke-width: 1.5"}]
    end

    test "a mix of two colors at a literal share is a literal; a mix with transparent is an opacity" do
      css = """
      .a { background: color-mix(in srgb, var(--color-base-300) 55%, var(--color-base-100)); }
      .b { border-color: color-mix(in srgb, var(--line) 50%, transparent); }
      .c { background: var(--color-tray); }
      """

      assert DesignValues.literals_of("x.css", css) ==
               [{1, "color-mix(in srgb, var(--color-base-300) 55%, var(--color-base-100))"}]
    end

    test "a comment and an @import, @source or @plugin line hold no literal, and the line count stays" do
      css = """
      @import "../../../assets/css/app.css";
      @source "./px";
      /* a #1d232a color
         and 12px */
      .a { color: #000; }
      """

      assert DesignValues.literals_of("x.css", css) == [{5, "#000"}]
    end
  end

  describe "a template" do
    test "an arbitrary Tailwind value with a length or a color is a literal; a grid fraction or a name is not" do
      heex =
        ~s{<div class="p-[13px] bg-[#123456] fill-[rgb(1_2_3)] grid-cols-[auto_1fr] bg-[var(--line)]">}

      assert Enum.map(DesignValues.literals_of("x.heex", heex), &elem(&1, 1)) == [
               "bg-[#123456]",
               "fill-[rgb(1_2_3)]",
               "p-[13px]"
             ]
    end

    test "an arbitrary line height, stroke width, measure or mix of two colors is a literal; a theme name is not" do
      heex =
        ~s{<p class="leading-[1.4] stroke-[1.6] max-w-[75ch] bg-[color-mix(in_srgb,var(--a)_55%,var(--b))] } <>
          ~s{bg-[color-mix(in_srgb,var(--a)_50%,transparent)] leading-label stroke-icon max-w-measure bg-tray">}

      assert Enum.map(DesignValues.literals_of("x.heex", heex), &elem(&1, 1)) == [
               "bg-[color-mix(in_srgb,var(--a)_55%,var(--b))]",
               "leading-[1.4]",
               "max-w-[75ch]",
               "stroke-[1.6]"
             ]
    end

    test "an SVG stroke-width attribute draws an icon in its viewBox units and is no literal" do
      assert DesignValues.literals_of(
               "x.heex",
               ~s(<svg stroke="currentColor" stroke-width="1.5">)
             ) == []
    end

    test "a color of Tailwind's palette is a literal; a theme color is not" do
      heex = ~s(<p class="text-zinc-500 hover:bg-red-600 text-error bg-base-200">)

      assert Enum.map(DesignValues.literals_of("x.heex", heex), &elem(&1, 1)) == [
               "hover:bg-red-600",
               "text-zinc-500"
             ]
    end

    test "a style, fill or stroke attribute and a <style> element are read as a stylesheet" do
      html = """
      <svg fill="#a7e791" stroke="currentColor"></svg>
      <p style="margin: 4px"></p>
      <style>
        .a { color: rgb(1 2 3); }
      </style>
      """

      assert DesignValues.literals_of("x.html", html) == [{1, "#a7e791"}, {2, "4px"}, {4, "rgb("}]
    end

    test "the report names the file, the line and the literal" do
      assert DesignValues.report([{"a.css", 3, "#000"}]) =~ "a.css:3: #000"
    end

    test "a Card number or a length outside the read attributes is no literal" do
      heex = """
      <%!-- conductor#182 and 12px --%>
      <a href="#top" data-x="12px">Card #182</a>
      """

      assert DesignValues.literals_of("x.heex", heex) == []
    end
  end

  describe "a file with a shortcut: tag" do
    @tag :tmp_dir
    test "is skipped, and the same file without the tag is not", %{tmp_dir: dir} do
      tagged = Path.join(dir, "tagged.css")
      plain = Path.join(dir, "plain.css")
      File.write!(tagged, "/* shortcut: [sc-46] the landing page */\n.a { color: #000; }\n")
      File.write!(plain, ".a { color: #000; }\n")

      assert DesignValues.literals([tagged, plain]) == [{plain, 1, "#000"}]
    end

    test "counts only in the first 5 lines" do
      refute DesignValues.shortcut?(String.duplicate("\n", 5) <> "shortcut: [sc-46]")
      assert DesignValues.shortcut?("<%!-- shortcut: [sc-46] --%>")
    end
  end

  describe "the theme" do
    test "reads each daisyUI theme by its name and the variables of the @theme blocks" do
      css = """
      @plugin "daisyui/packages/bundle/daisyui-theme" {
        name: "dark";
        --color-base-100: #11151b; /* the page */
        --radius-box: 0.75rem;
      }
      @plugin "daisyui/packages/bundle/daisyui-theme" {
        name: "light";
        --color-base-100: #ffffff;
        --radius-box: 0.75rem;
      }
      @theme inline {
        --font-sans: Inter, sans-serif;
      }
      """

      assert DesignValues.themes(css) == %{
               "dark" => %{"--color-base-100" => "#11151b", "--radius-box" => "0.75rem"},
               "light" => %{"--color-base-100" => "#ffffff", "--radius-box" => "0.75rem"},
               "@theme" => %{"--font-sans" => "Inter, sans-serif"}
             }
    end

    test "the theme file holds the dark and the light theme with the same variables" do
      themes = DesignValues.themes()
      assert Map.keys(themes["dark"]) == Map.keys(themes["light"])
    end

    test "vars_read names each variable once, and none of a comment" do
      assert DesignValues.vars_read("a { color: var(--line); b: var( --line ); /* var(--x) */ }") ==
               [
                 "--line"
               ]
    end
  end

  describe "the design list" do
    @tag :tmp_dir
    test "reads each well-formed row of the table and the side doc, and skips a malformed row", %{
      tmp_dir: dir
    } do
      readme = Path.join(dir, "README.md")

      File.write!(readme, """
      Side doc: https://claude.ai/artifact/abc

      | Screen | Design | States | Card | Approved |
      |---|---|---|---|---|
      | Landing page | `landing.html` | page | conductor#46 | Approved 2026-12-05: "yes" |
      | Progress page | progress.html | empty, one | conductor#182 | Waiting |
      | Board | `board.html` | empty | conductor#182 |
      """)

      assert DesignValues.screens(readme) == %{
               doc: "https://claude.ai/artifact/abc",
               screens: [
                 %{
                   screen: "Landing page",
                   file: "landing.html",
                   states: ["page"],
                   card: 46,
                   approved: ~s(Approved 2026-12-05: "yes")
                 }
               ]
             }
    end

    @tag :tmp_dir
    test "has no side doc when no line names it", %{tmp_dir: dir} do
      readme = Path.join(dir, "README.md")
      File.write!(readme, "| Screen | Design | States | Card | Approved |\n")
      assert DesignValues.screens(readme) == %{doc: nil, screens: []}
    end

    test "states reads each data-state of a screen once, in order" do
      html =
        ~s(<section data-state="empty"></section><i data-state="one"></i><b data-state="empty"></b>)

      assert DesignValues.states(html) == ["empty", "one"]
    end

    @tag :tmp_dir
    test "reads each well-formed row of the table Components, and only that table", %{
      tmp_dir: dir
    } do
      readme = Path.join(dir, "README.md")

      File.write!(readme, """
      ## Screens

      | Landing page | `landing.html` | page | conductor#46 | Waiting |

      ## Components

      | Part | Module | Story | States |
      |---|---|---|---|
      | Lane (`lane/1`) | `ConductorWeb.ScreenComponents` | `storybook/screen/lane.story.exs` | working, long |
      | Broken row | ConductorWeb.ScreenComponents | lane.story.exs | working |

      ## Files

      | Not a part | `Some.Module` | `storybook/x.story.exs` | a |
      """)

      assert DesignValues.components(readme) == [
               %{
                 part: "Lane (`lane/1`)",
                 module: ConductorWeb.ScreenComponents,
                 story: "storybook/screen/lane.story.exs",
                 states: ["working", "long"]
               }
             ]
    end

    @tag :tmp_dir
    test "has no components when the README has no table Components", %{tmp_dir: dir} do
      readme = Path.join(dir, "README.md")
      File.write!(readme, "## Screens\n")
      assert DesignValues.components(readme) == []
    end
  end

  describe "a story state" do
    @iframe ~s(<html><body><div data-phx-main><div class="p-4">) <>
              ~s(<span class="badge badge-sm text-idle hidden"><i></i>Stopped</span></div></div></body></html>)

    test "story_part reads the tag and the classes of the part in its story box" do
      assert DesignValues.story_part(@iframe) ==
               {"span", MapSet.new(~w(badge badge-sm text-idle hidden))}
    end

    test "story_part is nil when the state draws nothing" do
      assert DesignValues.story_part(~s(<div data-phx-main><div class="p-4"></div></div>)) == nil
    end

    test "a part is on the screens when an element of its tag holds its classes, but the display ones" do
      part = DesignValues.story_part(@iframe)
      screen = ~s(<p><span class="badge badge-sm text-idle gap-1.5">Stopped</span></p>)
      assert DesignValues.on_screens?(part, [screen])
    end

    test "a part is not on the screens when a class differs, or only another tag holds its classes" do
      part = DesignValues.story_part(@iframe)

      refute DesignValues.on_screens?(part, [~s(<span class="badge badge-sm text-error">x</span>)])

      refute DesignValues.on_screens?(part, [~s(<div class="badge badge-sm text-idle">x</div>)])
    end
  end

  describe "a baseline picture" do
    test "png_size reads the width and the height of a PNG from its header" do
      header = <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, 13::32, "IHDR", 390::32, 1212::32>>
      assert DesignValues.png_size(header <> <<8, 6, 0, 0, 0>>) == {390, 1212}
    end

    test "png_size fails on a file that is not a PNG" do
      assert_raise FunctionClauseError, fn -> DesignValues.png_size("GIF89a") end
    end
  end
end
