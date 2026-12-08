defmodule ConductorWeb.DevRoutes do
  @moduledoc """
  The routes of the tools of development only: the LiveDashboard at `/dev/dashboard` and the Swoosh mailbox preview at
  `/dev/mailbox`. `routes/0` adds them only when `:dev_routes` is set, so they are not in the production build. They
  live here, as the Storybook routes live in `ConductorWeb.StorybookRoutes`, so the router names only its own pages.
  """

  @dev_routes Application.compile_env(:conductor, :dev_routes, false)

  @doc "The routes of the development tools, for the router: only when the config sets `:dev_routes`."
  # The router runs this macro when it compiles, before the cover tool starts, so no test run can count its lines.
  # coveralls-ignore-start
  defmacro routes do
    if @dev_routes do
      quote do
        # If you want to use the LiveDashboard in production, you should put it behind authentication and allow only
        # admins to access it.
        import Phoenix.LiveDashboard.Router

        scope "/dev" do
          pipe_through [:browser, :dev_tools]

          live_dashboard "/dashboard", metrics: ConductorWeb.Telemetry
          forward "/mailbox", Plug.Swoosh.MailboxPreview
        end
      end
    end
  end

  # coveralls-ignore-stop
end
