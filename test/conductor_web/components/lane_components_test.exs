defmodule ConductorWeb.LaneComponentsTest do
  # The Success Criteria of conductor#485 that one part keeps on its own: the Engineer Card shows only its Card, a
  # Graph card of another repo shows its `#number` whole, and the tray of a Card in no open milestone is empty.
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ConductorWeb.LaneComponents

  test "the Engineer Card of a Card of another repo shows its whole number, a title of at most 2 lines, no now line and no description" do
    lane = %{
      id: "dendral-platform-758",
      number: "Dendral-Platform#758",
      title: "The Owner runs make tunnels as any user on any machine",
      pill: {"Blocked", :person},
      time: "1h 21m",
      eta: nil,
      timing: :on_time,
      href: "#",
      pr: nil,
      pr_href: "#"
    }

    doc =
      LazyHTML.from_fragment(
        render_component(&LaneComponents.lane_stack/1, id: "stack", lanes: [lane], top: lane.id)
      )

    [number] = doc |> LazyHTML.query("article > button > span.font-mono") |> Enum.to_list()
    assert String.trim(LazyHTML.text(number)) == "Dendral-Platform#758"
    refute "truncate" in classes(number)

    [title] = doc |> LazyHTML.query("article h3") |> Enum.to_list()
    assert "line-clamp-2" in classes(title)

    # The body holds the title and nothing more: no now line and no description.
    [body] = doc |> LazyHTML.query("article > div") |> Enum.to_list()
    assert body |> LazyHTML.query("p") |> Enum.empty?()
  end

  test "a Graph card of another repo truncates only the repo name, and shows its #number whole" do
    card = %{
      id: "dendral-dashboard#240",
      number: "dendral-dashboard#240",
      title: "Monitor shows a row for every backup heartbeat",
      state: :other,
      pill: {"Draft", :not_running},
      other: "Milestone 3",
      why: nil
    }

    doc = LazyHTML.from_fragment(render_component(&LaneComponents.graph_card/1, card: card))
    [repo] = doc |> LazyHTML.query("[data-card-ref] [data-repo]") |> Enum.to_list()
    [own] = doc |> LazyHTML.query("[data-card-ref] [data-own]") |> Enum.to_list()

    assert String.trim(LazyHTML.text(repo)) == "dendral-dashboard"
    assert "truncate" in classes(repo)
    assert String.trim(LazyHTML.text(own)) == "#240"
    assert "shrink-0" in classes(own) and "truncate" not in classes(own)

    # A Card of the page's repo shows its `#number` alone.
    doc =
      LazyHTML.from_fragment(
        render_component(&LaneComponents.graph_card/1, card: %{card | number: "#240"})
      )

    assert doc |> LazyHTML.query("[data-card-ref] [data-repo]") |> Enum.empty?()
    assert doc |> LazyHTML.query("[data-own]") |> LazyHTML.text() |> String.trim() == "#240"
  end

  test "the tray of a Card in no open milestone shows no milestone link and no text" do
    doc =
      LazyHTML.from_fragment(
        render_component(&LaneComponents.dependency_tray/1, card: "conductor-7", milestone: nil)
      )

    assert doc |> LazyHTML.query("[data-tray]") |> Enum.count() == 1
    assert doc |> LazyHTML.query("[data-milestone-link]") |> Enum.empty?()
    assert doc |> LazyHTML.query("[data-tray]") |> LazyHTML.text() |> String.trim() == ""
  end

  defp classes(node), do: node |> LazyHTML.attribute("class") |> List.first("") |> String.split()
end
