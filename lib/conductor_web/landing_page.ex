defmodule ConductorWeb.LandingPage do
  @moduledoc """
  The assigns of the landing page (conductor#46), which the app shows at `/landing` (`ConductorWeb.PageController`) and
  the public site at its root (`ConductorWeb.PublicSite`, conductor#375). One function gives both, so the two pages
  never drift apart. Only the public page adds the preview card (`public_assigns/0`).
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

  @doc """
  The assigns of the landing page of the public site: those of `assigns/1`, with its Docs links to `/docs/`, and the
  `preview` card that a chat app such as WhatsApp or Slack shows for a link to the site (conductor#420). A chat app runs
  no script and reads only the meta tags of the head, so the root layout writes them. The card names absolute URLs of
  `:public_url` of the config, so the app's own pages never carry it: they are not the public site. Its image is the
  repo's square avatar, the wing alone: a chat app shows it as a thumbnail of about 100 px, and prints the title and
  the tagline as text beside it (conductor#440).
  """
  @spec public_assigns() :: keyword()
  def public_assigns do
    base = Application.fetch_env!(:conductor, :public_url)

    preview = %{
      title: "Conductor",
      description: "Leave your agents working. Come back to merged code.",
      url: base <> "/",
      image: base <> ~p"/images/avatar.png",
      image_alt: "The Conductor wing, green on a dark background",
      image_width: 1024,
      image_height: 1024
    }

    [{:preview, preview} | assigns("/docs/")]
  end
end
