defmodule ConductorWeb.ScreenComponents do
  @moduledoc """
  The parts that repeat across the four release screens (conductor#248): the landing page, the Progress page, the
  public board and the Controls page. Each part looks as it looks on the approved designs of `test/visual/designs/`,
  and each has one story page in `storybook/screen/` that holds all its states.

  Every color, radius and type value comes from the one daisyUI theme of `assets/css/app.css`; sizes come from the
  Tailwind scale. A color says one thing (the color rule of the theme): green (`success`) done or working now, amber
  (`warning`) waits, red (`error`) needs the Owner, grey (`idle`) stopped on purpose or no data yet.

  The screen Cards (conductor#46, conductor#182, conductor#203) build their pages from these parts.
  """

  use Phoenix.Component
  use Gettext, backend: ConductorWeb.Gettext

  import ConductorWeb.CoreComponents, only: [icon: 1, translate_error: 1]

  alias Phoenix.LiveView.JS

  @states ~w(success warning error idle)a

  # The classes of a closed side menu: it lies left of the screen, hidden from the Owner and from focus. The menu's
  # transition slides only its `transform`, `ease-in` on the way out; `visibility` switches with no duration, after the
  # slide-out (its delay), so the slide-out plays in full. The page loads with them, so nothing moves at load
  # (conductor#363, conductor#383).
  @menu_closed "[transform:translateX(-100%)] invisible [transition-delay:0s,200ms] [transition-timing-function:ease-in]"

  # The classes of the side menu of an app page at load: closed below 1024 px, and a column on a wide screen, closed
  # when the root element says that the Owner left it closed (assets/js/side_menu.js, conductor#698).
  @menu_auto "max-lg:[transform:translateX(-100%)] max-lg:invisible lg:in-data-[side-menu=closed]:[transform:translateX(-100%)] lg:in-data-[side-menu=closed]:invisible"

  @doc """
  The bar at the top of every page: the wing mark and the name, a badge that says what the page is, the theme switch,
  and the side-panel icon that opens and closes the side menu (`side_menu/1`). The icon shows at each width
  (conductor#383). On an app page the menu loads as the Owner left it on a wide screen, a column that is open until the
  Owner closes it, and closed below 1024 px (`menu={:column}`); on the start page it loads closed at each width (`menu={:drawer}`). The public board has no side
  menu (`menu={:none}`).

  The icons follow the Owner's guide, the Dendral server monitor: the theme switch shows a sun of 16 px in the dark
  theme and a moon in the light one, and to its right the side-panel icon of 20 px, a rounded box with a line near its
  right edge, whose right strip is filled while the menu is open. Its `aria-expanded` and its label follow the menu.

  The hook `.SideMenuToggle` of the icon opens and closes the menu, at each width. An app page loads with
  `data-menu-auto`: the icon's look then follows the width and the choice that the browser saved, and the hook sets
  `aria-expanded` and the label for them at mount, and again when the width crosses 1024 px. The first press drops
  `data-menu-auto`, and from then on the menu keeps its state at each width, until the next page load.

  A press on an app page at 1024 px or wider saves the state in the browser (`assets/js/side_menu.js`, conductor#698),
  so the next page loads as the Owner left this one. The first press also drops `?menu=open` from the address: a reload
  then follows the saved state, and not the big card that opened the page.

  The hook keeps the slide on the compositor: a press sets `will-change: transform` on the menu, and the end of the
  slide (`transitionend`) clears it. The spacer beside a wide column comes back at the start of an open, and goes at
  the end of a close, so the page beside the menu lays out once for each slide, never in a frame of it.
  """
  attr :badge, :string,
    default: nil,
    doc: "a short word next to the name, such as \"Live demo · read only\""

  attr :home, :string,
    default: "/",
    doc: "where the wing mark leads: the start page, the way back from each page"

  attr :menu, :atom,
    values: [:column, :drawer, :none],
    default: :column,
    doc:
      "the side menu of the page: a column on a wide screen (an app page), a drawer at each width, or none"

  attr :menu_open, :boolean,
    default: false,
    doc: "the side menu loads open, as after a press on a big card of the start page"

  @spec top_bar(map()) :: Phoenix.LiveView.Rendered.t()
  def top_bar(assigns) do
    assigns =
      assign(assigns,
        menu_closed: @menu_closed,
        menu_auto: @menu_auto,
        auto: assigns.menu == :column and not assigns.menu_open,
        open_label: gettext("Open the menu"),
        close_label: gettext("Close the menu")
      )

    ~H"""
    <header
      id="top-bar"
      class="sticky top-0 z-20 flex h-16 items-center gap-3 border-b border-line bg-base-100 px-4 sm:px-6"
    >
      <.link class="flex items-end gap-1" navigate={@home} aria-label="Conductor">
        <.wing_mark class="h-8 w-9 text-accent" />
        <span class="pb-0.5 text-2xl font-semibold italic leading-none tracking-tight text-accent">
          Conductor
        </span>
      </.link>
      <span :if={@badge} class="badge badge-outline badge-sm hidden text-muted sm:inline-flex">
        {@badge}
      </span>
      <div class="flex-1"></div>
      <.theme_switch />
      <button
        :if={@menu != :none}
        type="button"
        id="nav-toggle"
        class="group btn btn-ghost btn-circle"
        phx-hook=".SideMenuToggle"
        data-menu-auto={@auto}
        data-closed={@menu_closed}
        data-auto-closed={@menu_auto}
        data-open-label={@open_label}
        data-close-label={@close_label}
        aria-controls="side-menu"
        aria-expanded={to_string(@menu_open)}
        aria-label={if(@menu_open, do: @close_label, else: @open_label)}
      >
        <svg
          id="nav-icon-closed"
          class="size-5 group-aria-expanded:hidden lg:group-data-menu-auto:hidden lg:in-data-[side-menu=closed]:group-data-menu-auto:block"
          viewBox="0 0 16 16"
          fill="none"
          stroke="currentColor"
          stroke-width="1.25"
          aria-hidden="true"
        >
          <rect x="2" y="2.5" width="12" height="11" rx="2" /><path d="M10 2.5v11" />
        </svg>
        <svg
          id="nav-icon-open"
          class="hidden size-5 group-aria-expanded:block lg:group-data-menu-auto:block lg:in-data-[side-menu=closed]:group-data-menu-auto:hidden"
          viewBox="0 0 16 16"
          fill="none"
          stroke="currentColor"
          stroke-width="1.25"
          aria-hidden="true"
        >
          <rect x="2" y="2.5" width="12" height="11" rx="2" />
          <path d="M10 2.5h2a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2h-2z" fill="currentColor" stroke="none" />
        </svg>
      </button>
    </header>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".SideMenuToggle">
      // The side-panel icon opens and closes the side menu that its aria-controls names (conductor#383). It changes
      // the menu's classes and the attributes of the icon and the spacer through this.js(), so a patch of the page
      // keeps them. A press sets will-change on the menu; the end of its slide clears it, and after a close it drops
      // the spacer, so the page beside the menu lays out once, never in a frame of the slide. Only an app page has the
      // spacer: a press there on a wide screen saves the state for the next page load (side_menu.js, conductor#698).
      export default {
        mounted() {
          this.menu = document.getElementById(this.el.getAttribute("aria-controls"))
          this.space = document.getElementById("side-menu-space")
          this.wide = window.matchMedia("(min-width: 64rem)")
          this.follow = () => this.el.hasAttribute("data-menu-auto") && this.show(this.wide.matches && document.documentElement.dataset.sideMenu !== "closed")
          this.wide.addEventListener("change", this.follow)
          this.follow()
          this.el.addEventListener("click", () => this.toggle())
          this.menu.addEventListener("transitionend", (e) => e.target === this.menu && e.propertyName === "transform" && this.settle())
        },
        destroyed() { this.wide.removeEventListener("change", this.follow) },
        toggle() {
          const open = this.el.getAttribute("aria-expanded") !== "true"
          const js = this.js()
          js.removeAttribute(this.el, "data-menu-auto")
          this.space && js.removeAttribute(this.space, "data-menu-auto")
          js.addClass(this.menu, "will-change-transform")
          js.removeClass(this.menu, this.el.dataset.autoClosed)
          if (open) {
            this.space && js.removeAttribute(this.space, "data-closed")
            js.removeClass(this.menu, this.el.dataset.closed)
          } else {
            js.addClass(this.menu, this.el.dataset.closed)
          }
          this.show(open)
          // js() changes the classes in the next frame. The root element changes after them in the same frame, so the
          // classes of the page load never hide the menu before its slide.
          requestAnimationFrame(() => this.save(open))
          // Under reduced motion the menu has no transition, so no transitionend comes.
          if (getComputedStyle(this.menu).transitionProperty === "none") this.settle()
        },
        save(open) {
          if (this.space && this.wide.matches) window.dispatchEvent(new CustomEvent("phx:set-side-menu", { detail: { open } }))
          const url = new URL(window.location.href)
          if (!url.searchParams.has("menu")) return
          url.searchParams.delete("menu")
          window.history.replaceState(window.history.state, "", url)
        },
        settle() {
          const js = this.js()
          js.removeClass(this.menu, "will-change-transform")
          if (this.space && this.el.getAttribute("aria-expanded") === "false") js.setAttribute(this.space, "data-closed", "")
        },
        show(open) {
          const js = this.js()
          js.setAttribute(this.el, "aria-expanded", String(open))
          js.setAttribute(this.el, "aria-label", open ? this.el.dataset.closeLabel : this.el.dataset.openLabel)
        }
      }
    </script>
    """
  end

  @doc """
  The theme switch: two buttons, and the page shows the one of the other theme, the sun in the dark theme and the moon
  in the light one. A press sends "phx:set-theme", and `assets/js/theme.js` saves the choice. Until the visitor presses it, a
  page shows the system's theme. The top bar and the landing page's header hold it (conductor#364).
  """
  @spec theme_switch(map()) :: Phoenix.LiveView.Rendered.t()
  def theme_switch(assigns) do
    ~H"""
    <button
      type="button"
      id="theme-light"
      class="btn btn-ghost btn-circle hidden dark:inline-flex"
      phx-click={JS.dispatch("phx:set-theme")}
      data-phx-theme="light"
      aria-label={gettext("Switch to the light theme")}
    >
      <.icon name="hero-sun" class="size-4" />
    </button>
    <button
      type="button"
      id="theme-dark"
      class="btn btn-ghost btn-circle dark:hidden"
      phx-click={JS.dispatch("phx:set-theme")}
      data-phx-theme="dark"
      aria-label={gettext("Switch to the dark theme")}
    >
      <.icon name="hero-moon" class="size-4" />
    </button>
    """
  end

  @doc """
  The Conductor wing mark: five curves in the color of the text, on a 36 by 32 box. Every screen shows it: in the top
  bar and the foot of a page at `h-8 w-9`, larger in the landing page's header, and alone in the middle of the screen
  while the landing page loads. The caller gives its size and color in `class`.
  """
  attr :class, :any, default: nil, doc: "the size and color, such as \"h-8 w-9 text-accent\""

  @spec wing_mark(map()) :: Phoenix.LiveView.Rendered.t()
  def wing_mark(assigns) do
    ~H"""
    <svg
      class={["block flex-none", @class]}
      viewBox="0 0 36 32"
      fill="currentColor"
      aria-hidden="true"
    >
      <path d="M2 27C11 25 17 5 35 4C30 7 24 10 19 15C12 22 7 27 2 27Z" />
      <path d="M5 27C13 24 21 10 34 9C30 12 25 14 19 19C13 24 8 27 5 27Z" />
      <path d="M8 27C16 24 22 14 32 14C28 16 23 19 19 22C14 25 10 27 8 27Z" />
      <path d="M11 27C18 24 22 19 29 19C25 21 21 23 18 25C15 26 13 27 11 27Z" />
      <path d="M15 27C19 26 22 24 26 23C23 26 19 27 15 27Z" />
    </svg>
    """
  end

  @doc """
  The side menu: one link for each page that Conductor serves, the current page marked, and the Docs (conductor#363).
  The Card of the public board adds its link back.

  It lies at the left edge under the top bar. On an app page it loads as a column on a wide screen, open until the
  Owner closes it and then closed on each page (conductor#698), and closed below 1024 px; on the start page it loads
  closed at each width (`column={false}`). A press on a big card of the start page opens the page with the menu already
  open (`open`). At load nothing moves.

  The side-panel icon of the top bar slides it in from the left and out again, at each width (conductor#383). The menu
  lies out of the page flow at each width (`fixed`), with `contain: layout paint`, and the slide moves only its
  `transform`, for 200 ms, `ease-out` in and `ease-in` out, so the browser composites it; under reduced motion it does
  not move. On a wide app page a spacer of the menu's width (`#side-menu-space`) holds the page beside the column: it
  comes back at the start of the slide-in and goes at the end of the slide-out (`data-closed`), so the page changes
  its width once and not in each frame.
  """
  attr :current, :atom, values: [:progress, :controls, nil], default: nil

  attr :column, :boolean,
    default: true,
    doc:
      "an open column of the page on a wide screen; false: a drawer at each width, as on the start page"

  attr :open, :boolean, default: false, doc: "the menu loads open, with no slide-in"

  attr :inline, :boolean,
    default: false,
    doc: "draw the menu open in the flow of the page at every width, as its story does"

  @spec side_menu(map()) :: Phoenix.LiveView.Rendered.t()
  def side_menu(assigns) do
    assigns =
      assign(assigns,
        pages: [
          {:progress, gettext("Progress"), "/progress", "hero-chart-bar"},
          {:controls, gettext("Controls"), "/controls", "hero-adjustments-horizontal"}
        ],
        closed: if(assigns.column, do: @menu_auto, else: @menu_closed)
      )

    ~H"""
    <nav
      id="side-menu"
      class={[
        "flex w-52 shrink-0 flex-col gap-1 border-r border-line bg-base-100 p-3",
        !@inline &&
          "fixed bottom-0 left-0 top-16 z-30 shadow-lg [contain:layout_paint] transition-[transform,visibility] [transition-duration:200ms,0s] ease-out motion-reduce:transition-none",
        !@inline && !@open && @closed,
        !@inline && @column && "lg:shadow-none"
      ]}
      aria-label={gettext("Pages")}
    >
      <.link
        :for={{page, label, path, icon} <- @pages}
        navigate={path}
        aria-current={page == @current && "page"}
        class={[
          "flex min-h-11 items-center gap-3 rounded-field px-3 text-sm transition-colors",
          if(page == @current,
            do: "bg-base-300 font-semibold",
            else: "text-muted hover:bg-base-300 hover:text-base-content"
          )
        ]}
      >
        <.icon name={icon} class="size-5" />{label}
      </.link>
      <.link
        id="side-menu-docs"
        href={docs_path()}
        target="_blank"
        rel="noopener"
        class="flex min-h-11 items-center gap-3 rounded-field px-3 text-sm text-muted transition-colors hover:bg-base-300 hover:text-base-content"
      >
        <.icon name="hero-book-open" class="size-5" />{gettext("Docs")}
      </.link>
    </nav>
    <div
      :if={!@inline && @column}
      id="side-menu-space"
      data-menu-auto={!@open}
      class="hidden w-52 shrink-0 lg:block lg:data-closed:hidden lg:in-data-[side-menu=closed]:data-menu-auto:hidden"
      aria-hidden="true"
    >
    </div>
    """
  end

  @doc """
  The hero scene: the canvases of the landing hero's motion (assets/js/landing/hero-motion.js) and the still picture of
  its first frame, with the shade that darkens it toward the middle. The landing page shows it behind its headline, and
  the start page behind its links (conductor#363). The caller places it: it fills its nearest positioned parent, behind
  the content. A LiveView page passes `hook`, so the motion starts at each mount, also after a live navigation; the
  motion takes its graphite look from the nearest element of class `graphite`.

  The scene shows the motion, or the still picture when the motion cannot run, never both (conductor#387):
  assets/js/landing/hero-choice.js picks one before the page fades in. The picture holds its path in `data-src`, so the
  browser fetches it only when the still picture is chosen. Under reduced motion the canvases stay hidden and the still
  picture shows (assets/css/landing.css). A page that runs no script, such as a story page, passes `still`.

  The scripts mark the choice with `data-*` attributes on the inner `.study-scene`, not on the element of the hook: a
  LiveView patch removes from an ignored element each `data-*` attribute that its template lacks, and on the start page
  `ready.js` may choose the still picture before the LiveView joins. LiveView never patches the children of an ignored
  element.
  """
  attr :src, :string,
    required: true,
    doc: "the still picture, such as ~p\"/images/hero-first-frame.webp\""

  attr :id, :string, default: nil, doc: "required with `hook`"

  attr :hook, :boolean,
    default: false,
    doc: "start the motion through the LiveView hook HeroMotion"

  attr :still, :boolean,
    default: false,
    doc: "show the still picture at once, with no script: a story page"

  @spec hero_scene(map()) :: Phoenix.LiveView.Rendered.t()
  def hero_scene(assigns) do
    ~H"""
    <div
      id={@id}
      class="absolute inset-0 -z-10"
      aria-hidden="true"
      phx-hook={@hook && "HeroMotion"}
      phx-update={@hook && "ignore"}
    >
      <div class="study-scene absolute inset-0" data-still={@still} data-ready={@still}>
        <img
          src={@still && @src}
          data-src={@src}
          alt=""
          width="1536"
          height="1024"
          fetchpriority="high"
          class="size-full object-cover"
        />
        <canvas data-motion="threshold" class="absolute inset-0 size-full"></canvas>
        <canvas class="lens-pass absolute inset-0 size-full"></canvas>
        <div class="hero-shade absolute inset-0"></div>
      </div>
    </div>
    """
  end

  @doc """
  Whether a page loads with its side menu open: after a press on a big card of the start page, whose link holds
  `?menu=open` (conductor#363). The Progress and Controls pages read it at mount.
  """
  @spec menu_open?(map() | atom()) :: boolean()
  def menu_open?(%{"menu" => "open"}), do: true
  def menu_open?(_params), do: false

  @doc """
  The path of a page with its side menu open, for a big card of the start page.
  """
  @spec with_menu_open(String.t()) :: String.t()
  def with_menu_open(path), do: path <> "?menu=open"

  @doc """
  A big card of the start page (conductor#363): a link to one page of Conductor, with its icon, its name and one line
  on what the page shows. It lifts a little and takes the accent border on hover. The cards of Progress and Controls
  open the page with its side menu open (`with_menu_open/1`); the Docs card opens the Docs in a new tab, as the Docs
  have no link back.
  """
  attr :id, :string, required: true
  attr :href, :string, required: true
  attr :icon, :string, required: true, doc: "a hero icon, such as \"hero-chart-bar\""
  attr :title, :string, required: true
  attr :line, :string, required: true, doc: "one line on what the page shows"
  attr :new_tab, :boolean, default: false, doc: "open the page in a new tab"

  @spec big_card(map()) :: Phoenix.LiveView.Rendered.t()
  def big_card(assigns) do
    ~H"""
    <.link
      id={@id}
      href={@href}
      target={@new_tab && "_blank"}
      rel={@new_tab && "noopener"}
      class="group flex flex-col gap-2 rounded-box border border-line bg-base-100 p-4 transition hover:-translate-y-0.5 hover:border-accent hover:shadow-md sm:p-5"
    >
      <span class="flex items-center gap-2 text-lg font-semibold sm:text-base">
        <.icon name={@icon} class="size-5 text-accent" />{@title}
        <.icon
          name="hero-arrow-right"
          class="ml-auto size-4 text-muted transition-transform group-hover:translate-x-0.5"
        />
      </span>
      <span class="text-base text-muted sm:text-sm">{@line}</span>
    </.link>
    """
  end

  @doc """
  The path of the Docs (conductor#363):the first page of the Docs that `mix docs` writes and the build of each Deploy
  builds from its own commit. The endpoint serves them at `/docs`.
  """
  @spec docs_path() :: String.t()
  def docs_path, do: "/docs/index.html"

  @doc "The title of a page, and a line under it when the page needs one."
  attr :title, :string, required: true
  slot :inner_block, doc: "the line under the title"

  @spec page_title(map()) :: Phoenix.LiveView.Rendered.t()
  def page_title(assigns) do
    ~H"""
    <div class="px-4 pb-4 pt-6 sm:px-6 sm:pt-8">
      <h1 id="page-title" class="text-2xl font-bold tracking-tight sm:text-3xl">{@title}</h1>
      <p :if={@inner_block != []} class="mt-1 text-sm text-muted">{render_slot(@inner_block)}</p>
    </div>
    """
  end

  @doc """
  A panel: a titled box with its count on the right. With no content it shows its `empty` line.

  While its page loads (`loading`, conductor#603), the panel says "Loading" in place of its count, and three grey bars
  that pulse stand in for its content: the skeleton of the panel. A drawer of a milestone graph uses the same bars
  (`ConductorWeb.LaneComponents.milestone_drawer/1`).
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :count, :string, default: nil, doc: "the count or the scope on the right of the title"
  attr :empty, :string, default: nil, doc: "the line the panel shows when it holds nothing"

  attr :show_empty, :boolean,
    default: false,
    doc: "show the empty line, as for a slot that holds nothing, such as a list with no item"

  attr :loading, :boolean,
    default: false,
    doc: "the page loads the content: the panel shows its skeleton, marked \"Loading\""

  attr :class, :string, default: nil, doc: "more classes of the box, such as `@container`"
  slot :inner_block

  @spec panel(map()) :: Phoenix.LiveView.Rendered.t()
  def panel(assigns) do
    ~H"""
    <section
      id={@id}
      aria-busy={@loading && "true"}
      class={["min-w-0 rounded-box border border-line bg-base-100 p-4 sm:p-6", @class]}
    >
      <header class="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 border-b border-line pb-3">
        <h2 class="text-lg font-bold">{@title}</h2>
        <.loading_mark :if={@loading} />
        <p :if={@count && !@loading} class="text-sm text-muted">{@count}</p>
      </header>
      <%= if @loading do %>
        <.skeleton_bars />
      <% else %>
        <p :if={@inner_block == [] or @show_empty} class="py-6 text-center text-sm text-muted">
          {@empty}
        </p>
        {render_slot(@inner_block)}
      <% end %>
    </section>
    """
  end

  @doc """
  The word "Loading" of a skeleton, with a dot that pulses: the panel and the drawer of a graph say it while the page
  loads their content. Its `role="status"` lets a screen reader say it. A measure of the tray and the count "Merged
  today" say it with their own `label` until the Measures Sensor's first read since the start (conductor#685).
  """
  attr :id, :string, default: nil
  attr :label, :string, default: nil, doc: "the words of the mark; \"Loading\" when not given"
  attr :class, :string, default: "text-sm", doc: "the size of the words"

  @spec loading_mark(map()) :: Phoenix.LiveView.Rendered.t()
  def loading_mark(assigns) do
    ~H"""
    <p
      id={@id}
      role="status"
      data-loading
      class={["inline-flex items-center gap-2 text-muted", @class]}
    >
      <span
        class="size-2 rounded-full bg-idle animate-pulse motion-reduce:animate-none"
        aria-hidden="true"
        data-pulse
      ></span>
      {@label || gettext("Loading")}
    </p>
    """
  end

  @doc "The grey bars of a skeleton: three rows of falling width, as the rows of a list, that pulse."
  @spec skeleton_bars(map()) :: Phoenix.LiveView.Rendered.t()
  def skeleton_bars(assigns) do
    ~H"""
    <div data-skeleton class="flex flex-col gap-4 py-5" aria-hidden="true">
      <div
        :for={width <- ["w-full", "w-5/6", "w-2/3"]}
        class={[
          "h-4 rounded-full bg-base-300 animate-pulse motion-reduce:animate-none",
          width
        ]}
      >
      </div>
    </div>
    """
  end

  @doc """
  A to-do row: a Delay that needs the Owner (`:error`), or a Wait under its budget on the TechLead's list (`:warning`).
  An item of no Card, such as an unreachable Sensor, has no link. `dom_id` is the element id of the row: not `id`,
  as Phoenix Storybook gives an `id` attr to each variation and shows it in the code of the story.
  """
  attr :dom_id, :string, default: nil

  attr :card, :any,
    default: nil,
    doc: "the number of the Card, such as 182, or nil for an item of no Card"

  attr :title, :string, required: true
  attr :reason, :string, required: true
  attr :time, :string, required: true
  attr :state, :atom, values: [:error, :warning], required: true
  attr :href, :string, default: "#"

  @spec to_do_row(map()) :: Phoenix.LiveView.Rendered.t()
  def to_do_row(assigns) do
    ~H"""
    <li id={@dom_id} class="flex items-start gap-3 py-3">
      <span class={["mt-2 size-2 shrink-0 rounded-full", dot_class(@state)]} aria-hidden="true"></span>
      <div class="min-w-0 flex-1">
        <p class="truncate">
          <.card_link :if={@card} card={@card} href={@href} />
          {@title}
        </p>
        <p class="text-sm text-muted">{@reason}</p>
      </div>
      <p class="shrink-0 text-sm tabular-nums text-muted">{@time}</p>
    </li>
    """
  end

  # The link holds only the number: a space inside it would take the link's mono font and move the title.
  defp card_link(assigns) do
    ~H"""
    <.link class="link-hover font-mono text-sm text-muted" href={@href}>#{@card}</.link>
    """
  end

  @doc """
  A measure as a dashboard tile (conductor#582, `test/visual/designs/progress-motion.html`, item 8). The tile shows
  its label, its value with the dot of its state and its unit, and its chart over the hours of the window, or over the
  days of "Cards done per day" (`trend_line/1`). The tile ends with its note in the mono font.

  With no value, the tile shows a dash. `measured={false}` says that Conductor does not count the measure yet.
  `loading` says that no Sensor read the window since the start (conductor#685): the tile says "reading the last 24
  hours" with the loading mark of the page (`loading_mark/1`), and a grey bar that pulses stands in for its chart.

  The tile, its value, its chart and its note have the element ids `<id>`, `<id>-value`, `<id>-chart` and `<id>-note`.
  The chart's `clipPath`s need a unique `id` on the page.

  The tile holds its state in `data-state`, so a reader finds a measure that misses its goal (conductor#581). It holds
  its place on the page in `data-tile`. Each next tile draws in 90 ms later (`assets/css/progress_motion.css`).

  With `info`, the label has an info icon at its right, and the icon opens the info pop-up of the measure
  (`measure_info/1`, conductor#645), with the id `<id>-info`.
  """
  attr :id, :string, required: true
  attr :tile, :integer, default: 0, doc: "the place of the tile on the page, from 0"
  attr :label, :string, required: true
  attr :value, :string, default: nil
  attr :unit, :string, default: nil, doc: "the unit after the value, such as h or %"
  attr :measured, :boolean, default: true

  attr :loading, :boolean,
    default: false,
    doc: "no Sensor read the window since the start: the tile shows the loading mark, not a value"

  attr :detail, :string,
    required: true,
    doc: "the value of now and the goal, or why there is no value"

  attr :values, :list,
    default: [],
    doc: "the value of each hour of the window, nil for an hour with no value"

  attr :labels, :list,
    required: true,
    doc: "the label of each value on the axis, as `trend_line/1`"

  attr :end_label, :string, default: nil, doc: "the label of the right end, as `trend_line/1`"
  attr :span, :string, default: nil, doc: "what the line covers, as `trend_line/1`"
  attr :open_end, :boolean, default: false, doc: "the last value is not over, as `trend_line/1`"

  attr :states, :list, default: [], doc: "the state of each hour"
  attr :band, :any, default: nil, doc: "the normal band, {low, high}, in the units of the values"
  attr :state, :atom, values: @states, default: :idle

  attr :info, :map,
    default: nil,
    doc: "the words and numbers of the info pop-up, as `ConductorWeb.ProgressMeasures` gives them"

  @spec measure(map()) :: Phoenix.LiveView.Rendered.t()
  def measure(assigns) do
    assigns = assign(assigns, :chart, assigns.id <> "-chart")

    ~H"""
    <article
      id={@id}
      class="grid min-w-0 gap-1.5 rounded-box border border-line bg-base-100 px-4 pb-3 pt-3.5"
      data-measure
      data-state={@state}
      data-tile={@tile}
    >
      <div class="flex items-center justify-between gap-2">
        <p
          class="progress-fade text-tag font-semibold uppercase tracking-wide text-muted"
          data-fade="label"
        >
          {@label}
        </p>
        <.measure_info :if={@info} id={@id <> "-info"} label={@label} info={@info} state={@state} />
      </div>
      <.loading_mark
        :if={@loading}
        id={@id <> "-value"}
        label={gettext("reading the last 24 hours")}
        class="h-8 text-note"
      />
      <div
        :if={@loading}
        id={@chart}
        class="h-14 rounded-sm bg-base-300 animate-pulse motion-reduce:animate-none"
        aria-hidden="true"
        data-chart-loading
      >
      </div>
      <p
        :if={!@loading and !@measured}
        id={@id <> "-value"}
        class="progress-fade text-2xl font-bold text-idle"
        data-fade="value"
      >
        {gettext("not measured")}
      </p>
      <p
        :if={!@loading and @measured}
        id={@id <> "-value"}
        class="progress-fade flex items-center gap-2 text-2xl font-bold tabular-nums"
        data-fade="value"
      >
        <span class={["size-2.5 rounded-full", dot_class(@state)]} aria-hidden="true"></span>
        <span>{@value || "–"}</span>
        <small :if={@unit not in [nil, ""]} class="text-note font-medium text-muted">{@unit}</small>
      </p>
      <.trend_line
        :if={!@loading and @measured}
        id={@chart}
        label={@label}
        values={@values}
        labels={@labels}
        end_label={@end_label}
        span={@span}
        open_end={@open_end}
        states={@states}
        band={@band}
        state={@state}
      />
      <p
        :if={!@loading}
        id={@id <> "-note"}
        class="progress-fade font-mono text-xs text-muted"
        data-fade="note"
      >
        {@detail}
      </p>
    </article>
    """
  end

  @doc """
  The info icon of a measure and its info pop-up (conductor#645), as the Owner approved them in the design "Progress
  chart info pop-up". The icon is a drawn circle with a dot and a stem, 20 px, in the info color. It fills while its
  pop-up is open (`assets/css/measure_info.css`).

  The pop-up is an HTML `popover` that the icon opens (`popovertarget`). So the browser closes it at a click outside,
  at Escape and at its ×, and keeps one pop-up open at a time, with no script. `assets/js/measure_info.js` places it
  below or above its icon, and draws it as a drawer from the bottom of a phone. It holds, in this order:

    1. the name of the measure and what it counts;
    2. "Where it stands": a bar from 0 to the end of its scale. The bar is green to the goal, amber past it and red past
       the far line. With `warn_from`, it is amber from that value on, and red past the budget (conductor#732). A tick
       and a label stand at the goal. A grey line under the bar shows the normal band, and one sentence names it. A
       triangle in the color of the state stands at the value of now. A value past the end of the scale pins the
       triangle at the end, and its text says "(off the scale)";
    3. "When it turns red, usually": two or three causes; a measure with no goal never turns red, so it has none;
    4. "Weak data today", a yellow box, only with a caveat;
    5. the chart to read next, and "updates every 10 min".

  The content security policy forbids a `style` attribute, so the bar is an SVG with no `viewBox`, placed with
  attributes in percent. The browser lays out the pop-up only when it opens, so a closed pop-up costs no work.
  """
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :info, :map, required: true, doc: "as `ConductorWeb.ProgressMeasures` gives it"
  attr :state, :atom, values: @states, default: :idle

  @spec measure_info(map()) :: Phoenix.LiveView.Rendered.t()
  def measure_info(assigns) do
    assigns = assign(assigns, :bar, info_bar(assigns.info, assigns.state))

    ~H"""
    <button
      type="button"
      class="-m-0.5 grid size-6 flex-none cursor-pointer place-items-center rounded-full text-info transition-colors duration-(--t-info) hover:bg-info/10 focus-visible:outline-2 focus-visible:outline-info"
      popovertarget={@id}
      aria-label={gettext("What %{label} means", label: @label)}
      data-info-icon
    >
      <svg class="block size-5 stroke-thin" viewBox="0 0 20 20" fill="none" aria-hidden="true">
        <circle data-info-ring cx="10" cy="10" r="8.25" stroke="currentColor" />
        <circle data-info-ink cx="10" cy="6.3" r="1.15" />
        <rect data-info-ink x="9.1" y="8.7" width="1.8" height="5.4" rx="0.9" />
      </svg>
    </button>
    <div
      id={@id}
      popover="auto"
      role="dialog"
      aria-labelledby={@id <> "-title"}
      class="measure-info flex-col gap-3.5 rounded-2xl border border-line bg-base-300 px-4.5 pb-4 pt-4.5 text-base-content shadow-2xl"
      phx-mounted={JS.ignore_attributes(["style", "data-side"])}
      data-measure-info
    >
      <div
        data-info-handle
        class="-mt-1.5 mb-0.5 hidden h-1 w-10 self-center rounded-full bg-base-content/30"
      >
      </div>
      <div class="flex items-start justify-between gap-3">
        <div class="grid gap-1">
          <h4 id={@id <> "-title"} class="font-bold">{@label}</h4>
          <p data-info-counts class="text-note leading-card text-base-content/80">{@info.counts}</p>
        </div>
        <button
          type="button"
          class="-mr-1 -mt-1 cursor-pointer rounded-sm px-1 text-lg leading-none text-base-content/60 hover:text-base-content"
          popovertarget={@id}
          popovertargetaction="hide"
          aria-label={gettext("Close")}
          data-info-close
        >
          ×
        </button>
      </div>

      <div class="grid gap-1.5">
        <div class="flex justify-between gap-3 text-xs text-base-content/70">
          <span>{gettext("Where it stands")}</span>
          <span
            :if={@bar.now}
            data-info-now
            data-state={@state}
            class={["font-bold", text_class(@state)]}
          >
            {gettext("now")} {@bar.now}
          </span>
        </div>
        <svg data-info-bar class="block h-11 w-full overflow-visible" aria-hidden="true">
          <defs>
            <clipPath id={@id <> "-track"}>
              <rect x="0" y="10" width="100%" height="10" rx="5" />
            </clipPath>
          </defs>
          <g clip-path={"url(#" <> @id <> "-track)"}>
            <rect x="0" y="10" width="100%" height="10" class="fill-base-100" />
            <rect
              :for={{from, width, state} <- @bar.segments}
              x={from}
              y="10"
              width={width}
              height="10"
              data-segment={state}
              class={["opacity-55", fill_class(state)]}
            />
          </g>
          <rect
            :if={@info.band}
            data-info-band-line
            x={@bar.band_x}
            y="25"
            width={@bar.band_width}
            height="4"
            rx="2"
            class="fill-base-content/45"
          />
          <svg :if={@bar.goal} x={@bar.goal.x} y="4" overflow="visible">
            <rect x="-1" y="0" width="2" height="22" class="fill-base-content" />
          </svg>
          <svg
            :if={@bar.marker}
            data-info-marker
            data-state={@state}
            x={@bar.marker}
            y="0"
            overflow="visible"
          >
            <polygon points="-7,0 7,0 0,9" class={fill_class(@state)} />
          </svg>
          <g class="fill-base-content/70 font-mono text-tag">
            <text :if={@bar.zero?} x="0" y="42">0</text>
            <text
              :if={@bar.goal}
              data-info-goal
              x={@bar.goal.x}
              y="42"
              text-anchor={@bar.goal.anchor}
              class="fill-base-content"
            >
              {@info[:goal_word] || gettext("goal")} {@bar.goal.label}
            </text>
            <text x="100%" y="42" text-anchor="end">{@bar.scale}</text>
          </g>
        </svg>
        <p :if={@info.band} data-info-band class="text-xs text-base-content/70">
          {gettext("Grey line under the bar: the normal range, %{band}. A healthy day stays in it.",
            band: @info.band_label
          )}
        </p>
      </div>

      <div :if={@info.red != []} class="grid gap-1.5">
        <h5 class="text-xs font-semibold uppercase tracking-wide text-base-content/80">
          {gettext("When it turns red, usually")}
        </h5>
        <ul class="grid gap-1.5">
          <li :for={cause <- @info.red} data-info-red class="flex gap-2 text-note leading-card">
            <span class="mt-1.5 size-1.5 flex-none rounded-full bg-error" aria-hidden="true"></span>
            <span>{cause}</span>
          </li>
        </ul>
      </div>

      <div
        :if={@info.caveat}
        data-info-caveat
        data-state="warning"
        class="grid gap-1 rounded-card border border-warning/45 bg-warning/8 px-3 py-2.5"
      >
        <span class="text-xs font-bold text-warning">{gettext("Weak data today")}</span>
        <p class="text-note leading-card">{@info.caveat}</p>
      </div>

      <div class="flex items-center justify-between gap-3 border-t border-line/40 pt-2.5 text-xs text-base-content/70">
        <span data-info-next>
          {gettext("Look next:")}
          <a class="text-info hover:underline" href={elem(@info.next, 1)}>{elem(@info.next, 0)}</a>
        </span>
        <span>{gettext("updates every 10 min")}</span>
      </div>
    </div>
    """
  end

  # The bar of an info pop-up, in percent of its scale: the segments of the states, the band, the goal tick and its
  # label, the triangle of now and its text. A value past the end of the scale pins the triangle at the end.
  defp info_bar(info, state) do
    {scale, scale_label} = info.scale
    at = fn value -> round1(min(max(value / scale * 100, 0), 100)) end
    goal = info.goal && at.(elem(info.goal, 0))
    green_to = if info[:warn_from], do: at.(info.warn_from), else: goal
    {band_x, band_width} = band_line(info.band, at)
    {marker, now} = now_mark(info.now, state, scale, at)

    %{
      segments: segments(info.rising, green_to, info.far && at.(info.far)),
      goal: goal && goal_tick(goal, elem(info.goal, 1)),
      zero?: goal == nil or goal >= 8,
      scale: scale_label,
      band_x: band_x,
      band_width: band_width,
      marker: marker,
      now: now
    }
  end

  # The grey line of the normal band, at least 1.5 % wide, so a band of one value still shows. No band has no line.
  defp band_line(nil, _at), do: {nil, nil}

  defp band_line({low, high}, at),
    do: {percent(at.(low)), percent(max(at.(high) - at.(low), 1.5))}

  # The triangle of now and its text. An idle measure has no triangle.
  defp now_mark(nil, _state, _scale, _at), do: {nil, nil}

  defp now_mark({value, _label} = now, state, scale, at),
    do: {state != :idle && percent(at.(value)), now_label(now, scale)}

  # The bar's states from 0 to the end: a measure that rises to its goal is amber below it and green past it; any
  # other measure is green to its goal, amber past it, and red past its far line.
  defp segments(_rising, nil, _far), do: []

  defp segments(true, goal, _far), do: runs([{0, :warning}, {goal, :success}])

  defp segments(false, goal, nil), do: runs([{0, :success}, {goal, :warning}])

  defp segments(false, goal, far), do: runs([{0, :success}, {goal, :warning}, {far, :error}])

  defp runs(starts) do
    ends = tl(Enum.map(starts, &elem(&1, 0))) ++ [100]

    for {{from, state}, to} <- Enum.zip(starts, ends),
        to > from,
        do: {percent(from), percent(to - from), state}
  end

  # The goal tick and its label. Near an end, the label starts or ends at the tick, so it stays on the bar.
  defp goal_tick(x, label) do
    anchor =
      cond do
        x < 8 -> "start"
        x > 92 -> "end"
        true -> "middle"
      end

    %{x: percent(x), label: label, anchor: anchor}
  end

  defp now_label({value, label}, scale) when value > scale,
    do: label <> " " <> gettext("(off the scale)")

  defp now_label({_value, label}, _scale), do: label

  # The text of now shows only with a value, so never in the idle state.
  defp text_class(:success), do: "text-success"
  defp text_class(:warning), do: "text-warning"
  defp text_class(:error), do: "text-error"

  @doc """
  The chart of a measure over the hours of a window, or over days (conductor#733), as a dashboard sparkline
  (conductor#582, conductor#619). It has these parts:

    * a grey normal band, and a faint shade behind each run of hours off goal;
    * a line in the color of the state of each hour;
    * a tick at each hour, long at an hour with a label;
    * a dot at the end, in the state of now;
    * the axis: each label at its hour, and `end_label` at the right. A label closer than 3 hours to the end gives way.

  `labels` gives the label of each value on the axis, nil for none. A chart of days gives dates, and each part above
  then stands for a day. The first hour is at the left, and now is at the right.
  The line from an hour to the next one has the state of the first. So an hour off goal from 1 PM is amber from 1 PM to 2 PM. With fewer than two hours of value, the
  chart draws nothing.

  An hour with no value is a gap in the line. A value between two gaps has no line, so a small dot shows it. With
  `open_end`, the last value still changes, such as the count of today, so the line to it is dashed.

  Two stretched SVGs draw the band and the shades, then the line and the ticks. Each run of one state has one
  `clipPath` of the line. A window over the line, `data-reveal`, slides in from the left. Its content slides back the
  same distance, so the line and its ticks show from left to right (`assets/css/progress_motion.css`). The draw-in
  moves only HTML layers with `transform` and `opacity`, so the browser lays out nothing while it plays.

  A third SVG with no `viewBox` places the end dot. The axis SVG places its labels. Both use attributes in percent, so
  they keep their shape at each width. The chart is 56 px high, as its `viewBox`, so a `y` of the chart is a pixel of
  the third SVG. The content security policy forbids a `style` attribute, so no element has one. `id` names the
  `clipPath`s, so it must be unique on the page.
  """
  attr :id, :string, required: true
  attr :label, :string, default: nil, doc: "the name of the measure, for a screen reader"

  attr :values, :list,
    required: true,
    doc: "the value of each hour, nil for an hour with no value"

  attr :labels, :list,
    required: true,
    doc: "the label of each value on the axis, such as 6 AM or Dec 2, nil for none"

  attr :end_label, :string, default: nil, doc: "the label of the right end; \"now\" by default"

  attr :span, :string,
    default: nil,
    doc: "what the line covers, for a screen reader; each hour of the last 24 hours by default"

  attr :open_end, :boolean,
    default: false,
    doc: "the last value is not over: the line to it is dashed"

  attr :states, :list, default: [], doc: "the state of each hour; idle when it is missing"
  attr :band, :any, default: nil, doc: "{low, high}, in the units of the values"

  attr :state, :atom,
    default: nil,
    doc: "the state of now, one of success, warning, error and idle; the last hour's by default"

  @spec trend_line(map()) :: Phoenix.LiveView.Rendered.t()
  def trend_line(assigns) do
    assigns =
      assign(assigns,
        chart: chart(assigns),
        end_label: assigns.end_label || gettext("now"),
        span: assigns.span || gettext("each hour of the last 24 hours")
      )

    ~H"""
    <div
      :if={@chart}
      id={@id}
      class="relative"
      data-chart
      role="img"
      aria-label={@label && "#{@label}, #{@span}"}
    >
      <div class="relative h-14">
        <svg
          class="progress-fade absolute inset-0 size-full overflow-visible"
          viewBox={"0 0 #{@chart.width} #{@chart.height}"}
          preserveAspectRatio="none"
          aria-hidden="true"
          data-fade="band"
        >
          <rect
            :if={@chart.band}
            class="fill-band"
            data-band
            x="0"
            y={elem(@chart.band, 0)}
            width={@chart.width}
            height={elem(@chart.band, 1)}
          />
          <g data-shades>
            <rect
              :for={run <- @chart.runs}
              :if={run.state in [:warning, :error]}
              class={[fill_class(run.state), "opacity-(--mark-opacity)"]}
              data-shade
              data-state={run.state}
              data-from={run.from}
              data-to={run.to}
              x={run.x}
              y="2"
              width={run.width}
              height={@chart.height - 4}
            />
          </g>
        </svg>
        <div class="progress-draw absolute -inset-x-1 -top-1 -bottom-2 overflow-hidden" data-reveal>
          <div class="progress-draw-hold size-full px-1 pb-2 pt-1" data-drawn>
            <svg
              class="block h-14 w-full overflow-visible"
              viewBox={"0 0 #{@chart.width} #{@chart.height}"}
              preserveAspectRatio="none"
              aria-hidden="true"
            >
              <defs>
                <clipPath :for={{run, k} <- Enum.with_index(@chart.runs)} id={"#{@id}-run-#{k}"}>
                  <rect x={run.x} y="-10" width={run.width} height={@chart.height + 20} />
                </clipPath>
              </defs>
              <path
                :for={{run, k} <- Enum.with_index(@chart.runs)}
                class={["fill-none stroke-chart", stroke_class(run.state)]}
                data-run
                data-state={run.state}
                data-from={run.from}
                data-to={run.to}
                d={@chart.path}
                stroke-linejoin="round"
                stroke-linecap={if(run.dashed, do: "butt", else: "round")}
                stroke-dasharray={run.dashed && "3 3"}
                data-dashed={run.dashed}
                vector-effect="non-scaling-stroke"
                clip-path={"url(##{@id}-run-#{k})"}
              />
              <line
                :for={tick <- @chart.ticks}
                class="stroke-line"
                data-tick
                x1={tick.x}
                x2={tick.x}
                y1={@chart.height}
                y2={tick.y}
                vector-effect="non-scaling-stroke"
              />
            </svg>
          </div>
        </div>
      </div>
      <svg
        class="progress-fade block h-3.75 w-full overflow-visible"
        aria-hidden="true"
        data-axis
        data-fade="axis"
      >
        <text
          :for={label <- @chart.axis}
          class="fill-muted text-tag tabular-nums"
          x={percent(label.x)}
          y="100%"
          text-anchor={label.anchor}
        >
          {label.text}
        </text>
        <text class="fill-base-content text-tag tabular-nums" x="100%" y="100%" text-anchor="end">
          {@end_label}
        </text>
      </svg>
      <svg
        class="progress-pop absolute inset-0 size-full overflow-visible"
        aria-hidden="true"
        data-end-layer
      >
        <circle
          :for={dot <- @chart.lone}
          class={fill_class(dot.state)}
          data-lone
          cx={percent(dot.x)}
          cy={dot.y}
          r="1.5"
        />
        <circle
          class={fill_class(@state || @chart.state)}
          data-end
          data-state={@state || @chart.state}
          cx={percent(@chart.end.x)}
          cy={@chart.end.y}
          r="3.5"
        />
      </svg>
    </div>
    """
  end

  @doc "An alert: a source that does not answer (`:error`), or a saved change (`:success`)."
  attr :kind, :atom, values: [:error, :success], required: true
  slot :inner_block, required: true

  @spec notice(map()) :: Phoenix.LiveView.Rendered.t()
  def notice(assigns) do
    ~H"""
    <div
      role={if(@kind == :error, do: "alert", else: "status")}
      class={["alert alert-soft", if(@kind == :error, do: "alert-error", else: "alert-success")]}
    >
      <.icon
        name={if(@kind == :error, do: "hero-exclamation-triangle", else: "hero-check-circle")}
        class="size-5"
      />
      <span>{render_slot(@inner_block)}</span>
    </div>
    """
  end

  @doc """
  A number field of a form: its label, the number with its unit, and its hint, or its error in red in place of the
  hint.
  """
  attr :field, Phoenix.HTML.FormField, required: true
  attr :label, :string, required: true
  attr :hint, :string, required: true
  attr :unit, :string, default: nil, doc: "the unit after the number, such as %"

  @spec number_field(map()) :: Phoenix.LiveView.Rendered.t()
  def number_field(assigns) do
    assigns = assign(assigns, :errors, Enum.map(assigns.field.errors, &translate_error/1))

    ~H"""
    <fieldset class="fieldset gap-1.5">
      <label class="fieldset-legend pb-0 text-sm font-medium" for={@field.id}>{@label}</label>
      <label class={["input w-full sm:w-48", @errors != [] && "input-error"]}>
        <input
          id={@field.id}
          name={@field.name}
          type="number"
          value={@field.value}
          class="tabular-nums"
          aria-invalid={@errors != [] && "true"}
        />
        <span :if={@unit} class="text-muted">{@unit}</span>
      </label>
      <p :for={error <- @errors} class="text-sm text-error">{error}</p>
      <p :if={@errors == []} class="text-sm text-muted">{@hint}</p>
    </fieldset>
    """
  end

  # The chart of `values` (one for each hour, nil for none) on a box 300 wide and 56 high. 0 is at 5 above the foot.
  # The highest of the values and the band is at 5 under the top, with room. Hour `i` of `n` is at `300 * i / (n - 1)`.
  # Each run is a stretch of hours of one state, from its first hour to the hour after its last one.
  @chart_width 300
  @chart_height 56
  @chart_pad 5

  defp chart(%{values: values} = assigns) do
    measured = for {value, i} <- Enum.with_index(values), value != nil, do: {i, value}
    if length(measured) < 2, do: nil, else: chart(assigns, length(values), measured)
  end

  defp chart(assigns, n, measured) do
    x = fn i -> round1(@chart_width * i / (n - 1)) end
    y = height_scale(measured, assigns.band)
    states = Enum.map(0..(n - 1), &(Enum.at(assigns.states, &1) || :idle))
    end_dot = dot(List.last(measured), states, y)

    stretches = stretches(measured)

    %{
      path: path(stretches, x, y),
      lone: lone(stretches, states, y),
      width: @chart_width,
      height: @chart_height,
      runs: runs(states, x, assigns.open_end),
      ticks: ticks(assigns.labels, x),
      band: band_box(assigns.band, y),
      axis: axis(assigns.labels),
      end: end_dot,
      state: end_dot.state
    }
  end

  # The stretches of hours with a value: an hour with no value ends a stretch, so the line has a gap there.
  defp stretches(measured) do
    measured
    |> Enum.with_index()
    |> Enum.chunk_by(fn {{i, _value}, place} -> i - place end)
    |> Enum.map(fn stretch -> Enum.map(stretch, &elem(&1, 0)) end)
  end

  defp path(stretches, x, y) do
    Enum.map_join(stretches, " ", fn stretch ->
      "M" <> Enum.map_join(stretch, " L", fn {i, value} -> "#{x.(i)},#{y.(value)}" end)
    end)
  end

  # The dot of each value between two gaps. The last stretch holds the end, which has its own dot.
  defp lone(stretches, states, y),
    do: for([point] <- Enum.drop(stretches, -1), do: dot(point, states, y))

  # The dot of one hour: its place as a share of the width, its height, and the state of the hour.
  defp dot({i, value}, states, y),
    do: %{x: round1(100 * i / (length(states) - 1)), y: y.(value), state: Enum.at(states, i)}

  # A tick at each hour, under the chart: long at an hour with a label.
  defp ticks(labels, x),
    do:
      for(
        {label, i} <- Enum.with_index(labels),
        do: %{x: x.(i), y: @chart_height + if(label, do: 5, else: 2.5)}
      )

  # The y of a value: 0 at the foot, and the highest value with a sixth of room above it.
  defp height_scale(measured, band) do
    high = Enum.max(Enum.map(measured, &elem(&1, 1)) ++ band_values(band)) * 1.18
    high = if high <= 0, do: 1, else: high

    fn value ->
      round1(@chart_height - @chart_pad - value / high * (@chart_height - 2 * @chart_pad))
    end
  end

  # The runs of one state over the steps from each hour to the next: a step takes the state of its first hour. An idle
  # step, with no value, draws nothing. With an open end, the last step is a dashed run of its own.
  defp runs(states, x, open_end) do
    open = if open_end, do: length(states) - 2

    states
    |> Enum.drop(-1)
    |> Enum.with_index()
    |> Enum.chunk_by(fn {state, step} -> {state, step == open} end)
    |> Enum.reject(&match?([{:idle, _step} | _], &1))
    |> Enum.map(&run(&1, x, open))
  end

  defp run([{state, from} | _] = steps, x, open) do
    to = from + length(steps)
    width = round1(x.(to) - x.(from) + 0.01)
    %{state: state, dashed: from == open, from: from, to: to, x: x.(from), width: width}
  end

  # The labels of the axis at their hours (conductor#619). A label closer than 3 hours to the end gives way to the label
  # of the end.
  defp axis(labels) do
    n = length(labels)

    for {text, i} when text != nil and i <= n - 4 <- Enum.with_index(labels),
        do: %{
          x: round1(100 * i / (n - 1)),
          text: text,
          anchor: if(i == 0, do: "start", else: "middle")
        }
  end

  # A share of the width as an SVG length: `100%`, `37.5%`.
  defp percent(share) when share == trunc(share), do: "#{trunc(share)}%"
  defp percent(share), do: "#{share}%"

  defp band_box(nil, _y), do: nil
  defp band_box({low, high}, y), do: {y.(high), round1(y.(low) - y.(high))}

  defp band_values(nil), do: []
  defp band_values({low, high}), do: [low, high]

  defp round1(number), do: Float.round(number * 1.0, 1)

  defp stroke_class(:success), do: "stroke-success"
  defp stroke_class(:warning), do: "stroke-warning"
  defp stroke_class(:error), do: "stroke-error"

  defp dot_class(:success), do: "bg-success"
  defp dot_class(:warning), do: "bg-warning"
  defp dot_class(:error), do: "bg-error"
  defp dot_class(:idle), do: "bg-idle"

  defp fill_class(:success), do: "fill-success"
  defp fill_class(:warning), do: "fill-warning"
  defp fill_class(:error), do: "fill-error"
  defp fill_class(:idle), do: "fill-idle"
end
