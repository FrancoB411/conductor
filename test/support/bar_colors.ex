defmodule ConductorWeb.BarColors do
  @moduledoc """
  The colors of the milestone bar (conductor#667), read from the code itself: `parts/1` renders
  `ConductorWeb.LaneComponents.milestone_bar/1` and reads the fill and opacity classes of each part, and `color/3`
  finds the color of a fill class in a theme of `assets/css/app.css`, from the themes that the test reads with
  `Conductor.DesignValues.themes/0` (the boundary keeps `Conductor` out of `ConductorWeb`). `contrast/2`
  is the WCAG 2.2 contrast ratio of two colors, and `over/3` lays a color at an opacity over a background, as the
  browser does.
  """

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ConductorWeb.LaneComponents

  @doc """
  The bar of a milestone with done and running Cards, open or shipped: its height class, and the `:fill` (a color
  name) and `:opacity` (0 to 1) of its `:done` and `:run` parts.
  """
  def parts(shipped?) do
    html =
      render_component(&LaneComponents.milestone_bar/1,
        milestone: %{closed: 2, total: 5, running: 1},
        shipped: shipped?
      )

    doc = LazyHTML.from_fragment(html)
    [svg_class] = doc |> LazyHTML.query("svg[data-milestone-bar]") |> LazyHTML.attribute("class")

    %{
      height: Enum.find(String.split(svg_class), &String.starts_with?(&1, "h-")),
      done: part(doc, "[data-bar-done]"),
      run: part(doc, "[data-bar-run]")
    }
  end

  defp part(doc, selector) do
    [class] = doc |> LazyHTML.query(selector) |> LazyHTML.attribute("class")
    classes = String.split(class)

    %{
      fill: Enum.find_value(classes, &strip(&1, "fill-")),
      opacity:
        case Enum.find_value(classes, &strip(&1, "opacity-")) do
          nil -> 1.0
          share -> String.to_integer(share) / 100
        end
    }
  end

  defp strip(class, prefix),
    do: if(String.starts_with?(class, prefix), do: String.replace_prefix(class, prefix, ""))

  @doc """
  The hex color of a color name (`accent`, `bar-done`) in a theme (`"dark"` or `"light"`) of `themes`: the theme's
  own `--color-<name>`, or the `@theme` block's `--color-<name>` with the theme's value of the variable it reads.
  """
  def color(themes, theme, name) do
    vars = Map.fetch!(themes, theme)
    key = "--color-" <> name

    case Map.fetch(vars, key) do
      {:ok, value} ->
        value

      :error ->
        [_, var] = Regex.run(~r/^var\((--[\w-]+)\)$/, Map.fetch!(themes["@theme"], key))
        Map.fetch!(vars, var)
    end
  end

  @doc "The color that the browser draws: `color` at `opacity` over the opaque `background`, as an RGB list."
  def over(color, opacity, background) do
    Enum.zip_with(rgb(color), rgb(background), fn c, b -> opacity * c + (1 - opacity) * b end)
  end

  @doc "The WCAG 2.2 contrast ratio of two colors, each a hex color or an RGB list."
  def contrast(a, b) do
    [la, lb] = Enum.map([a, b], &luminance/1)
    (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
  end

  defp luminance(color) do
    [r, g, b] = Enum.map(rgb(color), &channel(&1 / 255))
    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  defp channel(c) when c <= 0.04045, do: c / 12.92
  defp channel(c), do: :math.pow((c + 0.055) / 1.055, 2.4)

  defp rgb([_, _, _] = rgb), do: rgb

  defp rgb("#" <> <<r::binary-2, g::binary-2, b::binary-2>>),
    do: Enum.map([r, g, b], &String.to_integer(&1, 16))
end
