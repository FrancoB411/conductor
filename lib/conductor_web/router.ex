defmodule ConductorWeb.Router do
  use ConductorWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ConductorWeb.Layouts, :root}
    plug :protect_from_forgery

    # A page loads only files that Conductor serves, and holds no inline script or style: the root layout sets the theme
    # with assets/js/first_paint.js (conductor#46). Kept by test/features/conductor_46_test.exs.
    plug :put_secure_browser_headers, %{
      "content-security-policy" => "default-src 'self'; img-src 'self' data:"
    }
  end

  # The tools of dev and test only, the Storybook and the LiveDashboard: their own pages draw inline scripts and styles.
  # Neither is in the production build.
  pipeline :dev_tools do
    plug :put_secure_browser_headers, %{
      "content-security-policy" =>
        "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:"
    }
  end

  scope "/", ConductorWeb do
    pipe_through :browser

    # The start page (conductor#363): make start opens it, and it links to each page of Conductor.
    live "/", StartLive

    # The landing page (conductor#46), for visitors. `mix site.build` builds the same page for the public site (conductor#375).
    get "/landing", PageController, :home

    # /docs and /docs/ lead to the start page of the Docs (conductor#372). Plug.Static of the endpoint serves the files.
    get "/docs", PageController, :docs

    # The Progress page (conductor#182): local only, as the whole of Conductor listens on 127.0.0.1, and with no login,
    # by the Owner's decision of 2026-12-07. It only reads.
    live "/progress", ProgressLive

    # The Controls page, read only (conductor#203): the Owner saves a Setting through the API.
    live "/controls", ControlsLive
  end

  # The API: every Command, Query and webhook enters Conductor here, and only here (conductor#97). Its routes live in
  # Conductor.Inputs.API.Router.
  forward "/api", Conductor.Inputs.API.Router

  # The component gallery, /storybook, in dev and test only (conductor#248).
  require ConductorWeb.StorybookRoutes
  ConductorWeb.StorybookRoutes.routes()

  # The LiveDashboard and the Swoosh mailbox preview, in development only.
  require ConductorWeb.DevRoutes
  ConductorWeb.DevRoutes.routes()
end
