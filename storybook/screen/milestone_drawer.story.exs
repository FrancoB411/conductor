defmodule Storybook.Screen.MilestoneDrawer do
  # A drawer of the Milestones panel (conductor#485): closed, as the page loads it, and open with its graph; a
  # milestone of no Card, of one Card, of Cards all done, of no Card done, and of a long name, which wraps; and a drawer
  # of the Shipped panel, with no place and with its close date (conductor#499); and an open drawer whose graph waits to
  # draw, with the skeleton of a graph marked "Loading" (conductor#603); and a finished milestone that one repo, or
  # several repos, still hold open (conductor#715).
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.milestone_drawer/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0!")

  def variations do
    [
      %Variation{id: :closed, attributes: drawer(:closed, "Franco runs", false)},
      %Variation{id: :open, attributes: drawer(:open, "Franco runs", true)},
      %Variation{id: :no_cards, attributes: drawer(:no_cards, "A milestone with no Card", true)},
      %Variation{id: :one_card, attributes: drawer(:one_card, "Conductor shows", true)},
      %Variation{id: :all_done, attributes: drawer(:all_done, "Every Card", true)},
      %Variation{id: :none_done, attributes: drawer(:none_done, "Each Card of a wide", true)},
      %Variation{id: :long_name, attributes: drawer(:long_name, "Franco opens any Card", true)},
      %Variation{id: :shipped, attributes: shipped(drawer(:shipped, "Every Card", false))},
      %Variation{id: :loading, attributes: loading(drawer(:loading, "Franco runs", true))},
      %Variation{id: :still_open, attributes: still_open(:still_open, ["guides"])},
      %Variation{
        id: :still_open_in_repos,
        attributes:
          still_open(:still_open_in_repos, ["Dendral-Platform", "dendral-dashboard", "guides"])
      }
    ]
  end

  # The closed drawer of a finished milestone that each of `repos` still holds open.
  defp still_open(id, repos) do
    %{row: row} = attributes = drawer(id, "Every Card", false)
    %{attributes | row: %{row | still_open: for(repo <- repos, do: %{repo: repo, url: "#"})}}
  end

  # A drawer whose graph the page draws in the background: its skeleton.
  defp loading(%{row: row} = attributes),
    do: %{attributes | row: Map.put(row, :layouts, :pending)}

  # A drawer of the Shipped panel: no place, and the date of its close.
  defp shipped(%{row: row} = attributes),
    do: %{attributes | row: %{row | place: nil, closed_on: "Dec 16, 2026"}}

  # The row of the milestone whose title starts with `start`, with an element id of its own state.
  defp drawer(id, start, open),
    do: %{
      row: %{LaneSamples.milestone_row(&Stops.pill/1, start) | id: "drawer-#{id}"},
      open: open
    }
end
