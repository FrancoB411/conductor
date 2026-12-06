defmodule Storybook.Screen.NumberField do
  # A number field of the Controls page: its start value, with a unit, and a value out of range.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.number_field/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  defp field(name, value, errors \\ []) do
    form = Phoenix.Component.to_form(%{to_string(name) => value}, as: :settings, errors: errors)
    form[name]
  end

  def variations do
    [
      %Variation{
        id: :start,
        attributes: %{
          field: field(:engineer_limit, "3"),
          label: "Engineer limit",
          hint: "The most Engineers that run at one time."
        }
      },
      %Variation{
        id: :with_unit,
        attributes: %{
          field: field(:rate_low, "10"),
          label: "Up below",
          hint: "Under it, the limit goes up by one.",
          unit: "%"
        }
      },
      %Variation{
        id: :invalid,
        attributes: %{
          field:
            field(:engineer_limit, "9",
              engineer_limit: {"The limit is a whole number from 1 to the maximum, 6.", []}
            ),
          label: "Engineer limit",
          hint: "The most Engineers that run at one time."
        }
      }
    ]
  end
end
