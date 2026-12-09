defmodule ConductorWeb.StartLive do
  @moduledoc """
  The start page, `/` (conductor#363): the page that `make start` opens in the Owner's browser. It shows the wing mark,
  one line on what Conductor does, and a link to each surface: the Progress page, the Controls page and the Docs. It
  reads nothing, so it has no data states.

  The Owner's design of 2026-12-08: the heading is in the green of the logo, and the background is the motion of the
  landing hero (`hero_scene/1`, in its graphite look). The top bar shows the side-panel icon at each width, and the
  side menu is a drawer that loads closed. At phone width the text is larger and the spacing tighter. A press on the
  card of Progress or Controls opens the page with its side menu open (`?menu=open`), and the Docs card opens the Docs
  in a new tab, as the Docs have no link back.

  It loads as the landing page does (the Owner, 2026-12-09, conductor#387): the root layout starts it on the centered
  wing mark (`splash`) until Inter and its hero, the first frame of the motion or its still picture, are ready, then the
  page fades in (assets/js/landing/ready.js). After a live navigation the root stays as it was, so the page shows at
  once and only its scene fades in.
  """
  use ConductorWeb, :live_view

  import ConductorWeb.ScreenComponents

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, assign(socket, page_title: gettext("Conductor"), splash: true, links: links())}

  defp links do
    [
      %{
        id: "start-progress",
        path: with_menu_open("/progress"),
        icon: "hero-chart-bar",
        title: gettext("Progress"),
        line:
          gettext("What each Engineer does now, the to-do lists, the burn-down and the measures.")
      },
      %{
        id: "start-controls",
        path: with_menu_open("/controls"),
        icon: "hero-adjustments-horizontal",
        title: gettext("Controls"),
        line: gettext("The Settings that Conductor works by, such as the number of Engineers.")
      },
      %{
        id: "start-docs",
        path: docs_path(),
        new_tab: true,
        icon: "hero-book-open",
        title: gettext("Docs"),
        line: gettext("How Conductor works: the README, the guides and each module.")
      }
    ]
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div id="landing-splash" aria-hidden="true">
      <.wing_mark class="h-8 w-9 scale-150 text-accent" />
    </div>
    <div
      id="landing-page"
      class="graphite flex min-h-dvh flex-col bg-base-200 font-sans text-base-content antialiased"
    >
      <.top_bar menu={:always} />
      <.side_menu column={false} />
      <main
        id="main"
        class="hero-fade relative isolate flex flex-1 items-center justify-center overflow-hidden px-4 py-6 sm:px-6 sm:py-10"
      >
        <.hero_scene id="start-scene" src={~p"/images/hero-first-frame.webp"} hook />
        <%!-- In the light theme a pale layer lightens the dark picture, so the line under the heading stays legible. --%>
        <div class="absolute inset-0 -z-10 bg-base-200/50 dark:hidden" aria-hidden="true"></div>
        <div class="flex w-full max-w-3xl flex-col items-center gap-6 sm:gap-8">
          <div class="flex flex-col items-center gap-2 text-center sm:gap-3">
            <.wing_mark class="h-14 w-16 text-accent" />
            <h1 id="page-title" class="text-4xl font-bold tracking-tight text-accent">
              {gettext("Conductor")}
            </h1>
            <p class="max-w-lg text-base text-muted">
              {gettext("Leave your agents working, come back to merged code.")}
            </p>
          </div>
          <nav
            id="start-links"
            class="grid w-full gap-3 sm:grid-cols-3 sm:gap-4"
            aria-label={gettext("Pages")}
          >
            <.link
              :for={link <- @links}
              id={link.id}
              href={link.path}
              target={link[:new_tab] && "_blank"}
              rel={link[:new_tab] && "noopener"}
              class="group flex flex-col gap-2 rounded-box border border-line bg-base-100 p-4 transition hover:-translate-y-0.5 hover:border-accent hover:shadow-md sm:p-5"
            >
              <span class="flex items-center gap-2 text-lg font-semibold sm:text-base">
                <.icon name={link.icon} class="size-5 text-accent" />{link.title}
                <.icon
                  name="hero-arrow-right"
                  class="ml-auto size-4 text-muted transition-transform group-hover:translate-x-0.5"
                />
              </span>
              <span class="text-base text-muted sm:text-sm">{link.line}</span>
            </.link>
          </nav>
        </div>
      </main>
    </div>
    """
  end
end
