# Only where phoenix_storybook is loaded, as ConductorWeb.Storybook (conductor#248).
if Code.ensure_loaded?(PhoenixStorybook) do
  defmodule ConductorWeb.Storybook.StoryBox do
    @moduledoc """
    The box each story of `storybook/screen/` draws its states in: the body of a screen (its background, Inter and the
    text color), as the Storybook's sandbox sets a font of its own. The stories call it when the Storybook compiles
    them, so it is its own module, not a function of the backend.
    """

    @doc "The container of a story; `width` narrows the box for a part that sits in a column."
    @spec container(String.t() | nil) :: {:div, keyword()}
    def container(width \\ nil) do
      {:div,
       class:
         Enum.join(
           Enum.reject(
             ["w-full bg-base-200 p-4 font-sans text-base-content antialiased", width],
             &is_nil/1
           ),
           " "
         )}
    end
  end
end
