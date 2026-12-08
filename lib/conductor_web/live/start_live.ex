defmodule ConductorWeb.StartLive do
  @moduledoc """
  The start page, `/` (conductor#363): the page that `make start` opens in the Owner's browser. It shows the wing mark,
  one line on what Conductor does, and a link to each surface: the Progress page, the Controls page and the Docs. It
  reads nothing, so it has no data states.
  """
  use ConductorWeb, :live_view

  import ConductorWeb.ScreenComponents

  @impl true
  def mount(_params, _session, socket),
    do: {:ok, assign(socket, page_title: gettext("Conductor"), links: links())}

  defp links do
    [
      %{
        id: "start-progress",
        path: "/progress",
        icon: "hero-chart-bar",
        title: gettext("Progress"),
        line:
          gettext("What each Engineer does now, the to-do lists, the burn-down and the measures.")
      },
      %{
        id: "start-controls",
        path: "/controls",
        icon: "hero-adjustments-horizontal",
        title: gettext("Controls"),
        line: gettext("The Settings that Conductor works by, such as the number of Engineers.")
      },
      %{
        id: "start-docs",
        path: docs_path(),
        icon: "hero-book-open",
        title: gettext("Docs"),
        line: gettext("How Conductor works: the README, the guides and each module.")
      }
    ]
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex min-h-dvh flex-col bg-base-200 font-sans text-base-content antialiased">
      <.top_bar menu={false} />
      <main id="main" class="flex flex-1 items-center justify-center px-4 py-10 sm:px-6">
        <div class="flex w-full max-w-3xl flex-col items-center gap-8">
          <div class="flex flex-col items-center gap-3 text-center">
            <.wing_mark class="h-14 w-16 text-accent" />
            <h1 id="page-title" class="text-3xl font-bold tracking-tight sm:text-4xl">
              {gettext("Conductor")}
            </h1>
            <p class="max-w-lg text-sm text-muted sm:text-base">
              {gettext("Leave your agents working, come back to merged code.")}
            </p>
          </div>
          <nav id="start-links" class="grid w-full gap-4 sm:grid-cols-3" aria-label={gettext("Pages")}>
            <.link
              :for={link <- @links}
              id={link.id}
              href={link.path}
              class="group flex flex-col gap-2 rounded-box border border-line bg-base-100 p-5 transition hover:-translate-y-0.5 hover:border-accent hover:shadow-md"
            >
              <span class="flex items-center gap-2 font-semibold">
                <.icon name={link.icon} class="size-5 text-accent" />{link.title}
                <.icon
                  name="hero-arrow-right"
                  class="ml-auto size-4 text-muted transition-transform group-hover:translate-x-0.5"
                />
              </span>
              <span class="text-sm text-muted">{link.line}</span>
            </.link>
          </nav>
        </div>
      </main>
    </div>
    """
  end
end
