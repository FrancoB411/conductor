defmodule ConductorWeb.LandingPage do
  @moduledoc """
  The assigns of the landing page (conductor#46), which the app shows at `/landing` (`ConductorWeb.PageController`) and
  the public site at its root (`ConductorWeb.PublicSite`, conductor#375). One function gives both, so the two pages
  never drift apart.
  """

  use ConductorWeb, :verified_routes

  @doc """
  The assigns of the landing page, whose Docs links go to `docs`: `/docs/index.html` in the app, and `/docs/` on the
  public site. Its GitHub links go to `:github_url` of the config. The root layout starts the page on the centered
  wing mark (`splash`) until its fonts and its hero are ready, so nothing flashes: the first frame of the motion, or
  `hero`, the still picture of that frame, which the page loads only when the motion cannot run (conductor#387).
  """
  @spec assigns(String.t()) :: keyword()
  def assigns(docs) do
    [
      page_title: "Conductor: leave your agents working, come back to merged code",
      splash: true,
      hero: ~p"/images/hero-first-frame.webp",
      docs: docs,
      github: Application.fetch_env!(:conductor, :github_url),
      body_class:
        "graphite lights relative isolate min-h-dvh overflow-x-hidden bg-base-200 font-sans text-base-content antialiased"
    ]
  end
end
