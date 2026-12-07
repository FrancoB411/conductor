defmodule ConductorWeb.StorybookRoutes do
  @moduledoc """
  The routes of the component gallery (conductor#248): `/storybook`, and the assets it loads. phoenix_storybook is a
  dev and test dependency, so `routes/0` adds the routes only where it is loaded, and nothing in the production build.
  """

  @doc "The Storybook routes, for the router: only where phoenix_storybook is loaded."
  defmacro routes do
    if Code.ensure_loaded?(PhoenixStorybook) do
      quote do
        import PhoenixStorybook.Router

        scope "/" do
          storybook_assets()
        end

        scope "/", ConductorWeb do
          pipe_through [:browser, :dev_tools]
          live_storybook("/storybook", backend_module: ConductorWeb.Storybook)
        end
      end
    end
  end
end
