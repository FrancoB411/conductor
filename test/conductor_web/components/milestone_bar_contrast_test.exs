defmodule ConductorWeb.Components.MilestoneBarContrastTest do
  # The rule of conductor#667: every color of the milestone bar, at its opacity over the track, passes the WCAG 1.4.11
  # floor of 3:1 for graphics against the track (`base-300`) and against the panel (`base-100`), in both themes. The
  # test reads the colors from the bar that `ConductorWeb.LaneComponents.milestone_bar/1` renders and the theme of
  # `assets/css/app.css` (`ConductorWeb.BarColors`), so a new color or opacity of either one meets the rule.
  use ExUnit.Case, async: true

  alias ConductorWeb.BarColors

  @themes Conductor.DesignValues.themes()

  @floor 3.0

  for theme <- ["dark", "light"], shipped? <- [false, true], part <- [:done, :run] do
    @tag theme: theme, shipped: shipped?, part: part
    test "the #{part} part of #{if shipped?, do: "a shipped", else: "an open"} bar passes 3:1 in the #{theme} theme",
         %{theme: theme, shipped: shipped?, part: part} do
      %{fill: fill, opacity: opacity} = Map.fetch!(BarColors.parts(shipped?), part)
      track = BarColors.color(@themes, theme, "base-300")
      drawn = BarColors.over(BarColors.color(@themes, theme, fill), opacity, track)

      for {name, against} <- [track: track, panel: BarColors.color(@themes, theme, "base-100")] do
        ratio = BarColors.contrast(drawn, against)

        assert ratio >= @floor,
               "#{fill} at #{opacity} over the #{theme} track is #{Float.round(ratio, 2)}:1 against the #{name}"
      end
    end
  end

  test "the test finds a color below the floor: the light accent at full color over its track" do
    assert BarColors.contrast(
             BarColors.color(@themes, "light", "accent"),
             BarColors.color(@themes, "light", "base-300")
           ) < @floor
  end
end
