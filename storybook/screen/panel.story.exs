defmodule Storybook.Screen.Panel do
  # A panel of the Progress page, with no item, one item, a few and many; and its skeleton, marked "Loading", while
  # the page loads (conductor#603).
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.panel/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()
  def imports, do: [{ConductorWeb.ScreenComponents, to_do_row: 1}]

  def variations do
    [
      # The template gives `loading`: the snippet prints the attributes of the map in the order in which the VM made
      # their atoms, and that order of `:loading` differs from one run to the next. The other four keep one order.
      %Variation{
        id: :loading,
        template: "<.psb-variation loading={true} />",
        attributes: %{
          id: "owner-to-do",
          title: "Needs you",
          count: "0 Delays",
          empty: "Nothing needs you."
        }
      },
      %Variation{
        id: :empty,
        attributes: %{
          id: "owner-to-do",
          title: "Needs you",
          count: "0 Delays",
          empty: "Nothing needs you."
        }
      },
      %Variation{
        id: :one,
        attributes: %{id: "owner-to-do", title: "Needs you", count: "1 Delay"},
        slots: [
          """
          <ul class="divide-y divide-line">
            <.to_do_row card={117} title="When an Engineer session ends, Conductor records its exit"
              reason="The merge waits on your approval" time="2 h 10 min" state={:error} />
          </ul>
          """
        ]
      },
      %Variation{
        id: :short,
        attributes: %{
          id: "tech-lead-to-do",
          title: "The TechLead's list",
          count: "2 Waits under budget"
        },
        slots: [
          """
          <ul class="divide-y divide-line">
            <.to_do_row card={203} title="The Controls page" reason="Waits on CI, under its 20 min budget"
              time="5 min" state={:warning} />
            <.to_do_row card={216} title="Card state as Events" reason="Waits on review, under its 30 min budget"
              time="26 min" state={:warning} />
          </ul>
          """
        ]
      },
      %Variation{
        id: :long,
        attributes: %{
          id: "owner-to-do",
          title: "Needs you, and every Delay that waits on an answer only the Owner can give",
          count: "8 Delays"
        },
        slots: [
          """
          <ul class="divide-y divide-line">
            <.to_do_row :for={card <- [117, 46, 182, 203, 115, 159, 138, 94]} card={card}
              title="When an Engineer session ends, Conductor records its exit and its token counts, even after a crash"
              reason="Review asks a question only you can answer" time="2 h 10 min" state={:error} />
          </ul>
          """
        ]
      }
    ]
  end
end
