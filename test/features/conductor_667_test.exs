defmodule Conductor.Features.Conductor667Test do
  # dendral/conductor#667: each milestone bar of the Progress page is 4 px at 80% of its color, and a shipped
  # milestone's bar is a dark muted green with a dimmed name. The steps render the Milestones and the Shipped panels
  # (`ConductorWeb.LaneComponents.milestones_panel/1`, as `ConductorWeb.ProgressLive` draws them) and read each color
  # from the theme of `assets/css/app.css` (`ConductorWeb.BarColors`). The story pages and their baselines hold the look
  # (test/visual/stories.spec.mjs). Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar
  # sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-667.feature"

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ConductorWeb.BarColors

  @themes Conductor.DesignValues.themes()
  alias Conductor.Core.Stops
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.Storybook.LaneSamples

  # Scenario: An open milestone

  defgiven ~r/^the Milestones panel shows a milestone with done and running Cards\z/, _, _ do
    {:ok, %{shipped: false}}
  end

  defwhen ~r/^the Owner reads it in the dark theme\z/, _, state do
    {:ok, %{theme: "dark", bar: BarColors.parts(state.shipped)}}
  end

  defthen ~r/^its bar is 4 px high\z/, _, %{bar: bar} do
    # `h-1`: one step of Tailwind's spacing, 0.25rem, 4 px.
    assert bar.height == "h-1"
  end

  defthen ~r/^its done part is (?<done>#\w+) and its running part is (?<run>#\w+), each at 80% opacity\z/,
          %{done: done, run: run},
          state do
    assert_part(state, :done, done, 0.8)
    assert_part(state, :run, run, 0.8)
  end

  # Scenario: A shipped milestone

  defgiven ~r/^the Shipped panel shows a milestone that shipped\z/, _, _ do
    {:ok, %{shipped: true}}
  end

  defwhen ~r/^the Owner reads it\z/, _, state do
    {:ok, %{bar: BarColors.parts(state.shipped)}}
  end

  defthen ~r/^its bar is 4 px high and its done part is (?<dark>#\w+) in the dark theme and (?<light>#\w+) in the light theme, at full opacity\z/,
          %{dark: dark, light: light},
          %{bar: bar} = state do
    assert bar.height == "h-1"
    assert_part(Map.put(state, :theme, "dark"), :done, dark, 1.0)
    assert_part(Map.put(state, :theme, "light"), :done, light, 1.0)
  end

  defthen ~r/^its name is dimmed\z/, _, _ do
    assert "text-muted" in name_classes(true)
    refute "text-muted" in name_classes(false)
  end

  # Scenario: The light theme

  defgiven ~r/^the light theme\z/, _, _ do
    {:ok, %{theme: "light"}}
  end

  defwhen ~r/^the Owner reads an open milestone\z/, _, _ do
    {:ok, %{bar: BarColors.parts(false)}}
  end

  # Its Then step is the one of the open milestone.

  # Scenario: Every bar color passes the contrast floor

  defgiven ~r/^each bar color of both themes, at its opacity, over the track\z/, _, _ do
    colors =
      for theme <- ["dark", "light"], shipped? <- [false, true], part <- [:done, :run] do
        %{fill: fill, opacity: opacity} = Map.fetch!(BarColors.parts(shipped?), part)
        track = BarColors.color(@themes, theme, "base-300")
        {theme, fill, BarColors.over(BarColors.color(@themes, theme, fill), opacity, track)}
      end

    {:ok, %{colors: colors}}
  end

  defwhen ~r/^the contrast test computes its ratio against the track and the panel\z/,
          _,
          %{colors: colors} do
    ratios =
      for {theme, fill, drawn} <- colors, against <- ["base-300", "base-100"] do
        {"#{fill} in #{theme} against #{against}",
         BarColors.contrast(drawn, BarColors.color(@themes, theme, against))}
      end

    {:ok, %{ratios: ratios}}
  end

  defthen ~r/^each ratio is at least 3:1\z/, _, %{ratios: ratios} do
    # 2 themes x 2 bars x 2 parts x 2 backgrounds.
    assert length(ratios) == 16
    assert Enum.filter(ratios, fn {_, ratio} -> ratio < 3.0 end) == []
  end

  defp assert_part(%{theme: theme, bar: bar}, part, hex, opacity) do
    %{fill: fill, opacity: drawn} = Map.fetch!(bar, part)
    assert String.downcase(BarColors.color(@themes, theme, fill)) == hex
    assert drawn == opacity
  end

  # The classes of the name of a drawer of the Milestones panel, or of the Shipped panel.
  defp name_classes(shipped?) do
    row = %{LaneSamples.milestone_row(&Stops.pill/1, "Every Card") | place: nil}

    (&LaneComponents.milestones_panel/1)
    |> render_component(id: "panel", rows: [row], shipped: shipped?)
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[data-name]")
    |> LazyHTML.attribute("class")
    |> hd()
    |> String.split()
  end
end
