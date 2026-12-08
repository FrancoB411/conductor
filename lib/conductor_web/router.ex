defmodule ConductorWeb.Router do
  use ConductorWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ConductorWeb.Layouts, :root}
    plug :protect_from_forgery

    # shortcut: [sc-43d9c0a1] 'unsafe-inline' scripts and styles, because the generated root layout sets the theme with
    # an inline script; the upgrade path is conductor#46, which replaces the generated page and its layout
    plug :put_secure_browser_headers, %{
      "content-security-policy" =>
        "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:"
    }
  end

  scope "/", ConductorWeb do
    pipe_through :browser

    get "/", PageController, :home

    # The Progress page (conductor#182): local only, as the whole of Conductor listens on 127.0.0.1, and with no login,
    # by the Owner's decision of 2026-12-07. It only reads.
    live "/progress", ProgressLive
  end

  # The API: every Command, Query and webhook enters Conductor here, and only here (conductor#97). Its routes live in
  # Conductor.Inputs.API.Router.
  forward "/api", Conductor.Inputs.API.Router

  # The component gallery, /storybook, in dev and test only (conductor#248).
  require ConductorWeb.StorybookRoutes
  ConductorWeb.StorybookRoutes.routes()

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:conductor, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: ConductorWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
