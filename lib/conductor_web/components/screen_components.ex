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

  # The classes of the side menu of an app page at load: closed below 1024 px, open as a column on a wide screen.
  @menu_auto "max-lg:[transform:translateX(-100%)] max-lg:invisible"

  @doc """
  The bar at the top of every page: the wing mark and the name, a badge that says what the page is, the theme switch,
  and the side-panel icon that opens and closes the side menu (`side_menu/1`). The icon shows at each width
  (conductor#383). On an app page the menu loads open as a column on a wide screen and closed below 1024 px
  (`menu={:column}`); on the start page it loads closed at each width (`menu={:drawer}`). The public board has no side
  menu (`menu={:none}`).

  The icons follow the Owner's guide, the Dendral server monitor: the theme switch shows a sun of 16 px in the dark
  theme and a moon in the light one, and to its right the side-panel icon of 20 px, a rounded box with a line near its
  right edge, whose right strip is filled while the menu is open. Its `aria-expanded` and its label follow the menu.

  The hook `.SideMenuToggle` of the icon opens and closes the menu, at each width. An app page loads with
  `data-menu-auto`: the icon's look then follows the width, and the hook sets `aria-expanded` and the label for the
  width at mount, and again when the width crosses 1024 px. The first press drops `data-menu-auto`, and from then on
  the menu keeps its state at each width, until the next page load.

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
          class="size-5 group-aria-expanded:hidden lg:group-data-menu-auto:hidden"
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
          class="hidden size-5 group-aria-expanded:block lg:group-data-menu-auto:block"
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
      // the spacer, so the page beside the menu lays out once, never in a frame of the slide.
      export default {
        mounted() {
          this.menu = document.getElementById(this.el.getAttribute("aria-controls"))
          this.space = document.getElementById("side-menu-space")
          this.wide = window.matchMedia("(min-width: 64rem)")
          this.follow = () => this.el.hasAttribute("data-menu-auto") && this.show(this.wide.matches)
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
          js.addClass(this.menu, "will-change-transform")
          js.removeClass(this.menu, this.el.dataset.autoClosed)
          if (open) {
            this.space && js.removeAttribute(this.space, "data-closed")
            js.removeClass(this.menu, this.el.dataset.closed)
          } else {
            js.addClass(this.menu, this.el.dataset.closed)
          }
          this.show(open)
          // Under reduced motion the menu has no transition, so no transitionend comes.
          if (getComputedStyle(this.menu).transitionProperty === "none") this.settle()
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

  It lies at the left edge under the top bar. On an app page it loads open as a column on a wide screen, and closed
  below 1024 px; on the start page it loads closed at each width (`column={false}`). A press on a big card of the start
  page opens the page with the menu already open (`open`). At load nothing moves.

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
      class="hidden w-52 shrink-0 lg:block lg:data-closed:hidden"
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
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :count, :string, default: nil, doc: "the count or the scope on the right of the title"
  attr :empty, :string, default: nil, doc: "the line the panel shows when it holds nothing"

  attr :show_empty, :boolean,
    default: false,
    doc: "show the empty line, as for a slot that holds nothing, such as a list with no item"

  slot :inner_block

  @spec panel(map()) :: Phoenix.LiveView.Rendered.t()
  def panel(assigns) do
    ~H"""
    <section id={@id} class="min-w-0 rounded-box border border-line bg-base-100 p-4 sm:p-6">
      <header class="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 border-b border-line pb-3">
        <h2 class="text-lg font-bold">{@title}</h2>
        <p :if={@count} class="text-sm text-muted">{@count}</p>
      </header>
      <p :if={@inner_block == [] or @show_empty} class="py-6 text-center text-sm text-muted">
        {@empty}
      </p>
      {render_slot(@inner_block)}
    </section>
    """
  end

  @doc "A status badge: a dot and a word in the color of its state."
  attr :state, :atom, values: @states, required: true
  slot :inner_block, required: true

  @spec status_badge(map()) :: Phoenix.LiveView.Rendered.t()
  def status_badge(assigns) do
    ~H"""
    <span class={[
      "badge badge-outline badge-sm gap-1.5 whitespace-nowrap",
      badge_class(@state)
    ]}>
      <span class={["size-2 rounded-full", dot_class(@state)]} aria-hidden="true"></span>{render_slot(
        @inner_block
      )}
    </span>
    """
  end

  @doc """
  A lane: one running Engineer, with its Card, its state, its time in that state and the newest line of its Action
  log (conductor#182). Each value has its own element id, `lane-<card>-state`, `-time` and `-line`.
  """
  attr :card, :any, required: true, doc: "the number of the Card, such as 182"
  attr :title, :string, required: true
  attr :state, :atom, values: @states, required: true
  attr :label, :string, required: true, doc: "the state in words, such as \"Waiting on CI\""
  attr :time, :string, required: true, doc: "the time in this state, such as \"12 min\""
  attr :line, :string, default: nil, doc: "the newest line of the Card's Action log"

  attr :seconds, :integer,
    default: nil,
    doc: "the seconds in this state: with them, the browser counts the time up each 15 seconds"

  attr :stale, :boolean,
    default: false,
    doc: "the page shows an older state: its source does not answer"

  attr :href, :string, default: "#"

  @spec lane(map()) :: Phoenix.LiveView.Rendered.t()
  def lane(assigns) do
    ~H"""
    <article
      class={["card border border-line bg-base-100", @stale && "opacity-60"]}
      id={"lane-#{@card}"}
    >
      <div class="card-body gap-3 p-4">
        <div class="flex items-center justify-between gap-3">
          <.link class="link-hover font-mono text-sm text-muted" href={@href}>#{@card}</.link>
          <span id={"lane-#{@card}-state"}>
            <.status_badge state={@state}>{@label}</.status_badge>
          </span>
        </div>
        <h3 class="line-clamp-2 font-semibold leading-snug">{@title}</h3>
        <p class="text-sm">
          <span
            id={"lane-#{@card}-time"}
            class="text-lg font-semibold tabular-nums"
            phx-hook={@seconds && ".CountUp"}
            data-seconds={@seconds}
          >
            {@time}
          </span>
          <span class="text-muted">{gettext("in this state")}</span>
        </p>
        <p :if={@line} id={"lane-#{@card}-line"} class="line-clamp-2 text-sm text-muted">{@line}</p>
      </div>
    </article>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".CountUp">
      // The time in a state counts up in the browser between two updates of the page: the same words as the server
      // writes (ConductorWeb.Progress), from the seconds of the last update.
      export default {
        mounted() { this.start() },
        updated() { this.start() },
        destroyed() { clearInterval(this.timer) },
        start() {
          clearInterval(this.timer)
          const base = Number(this.el.dataset.seconds)
          const from = Date.now()
          this.timer = setInterval(() => {
            const minutes = Math.floor((base + Math.floor((Date.now() - from) / 1000)) / 60)
            this.el.textContent = minutes < 60 ? `${minutes} min` : `${Math.floor(minutes / 60)} h ${minutes % 60} min`
          }, 15000)
        }
      }
    </script>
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
  A measure: its label and group, the main number, its line on the normal band, and the goal. With no value it shows a
  dash; `measured={false}` says the measure is not counted yet. With a `dom_id`, the measure, its goal and its value
  have the element ids `<dom_id>`, `<dom_id>-goal` and `<dom_id>-value` (not `id`: Phoenix Storybook fills an `id`).
  """
  attr :dom_id, :string, default: nil
  attr :label, :string, required: true
  attr :group, :string, required: true, doc: "the goal of the measure: Speed or Reliability"
  attr :value, :string, default: nil
  attr :measured, :boolean, default: true
  attr :detail, :string, required: true, doc: "the goal and the period, or why there is no value"
  attr :values, :list, default: [], doc: "the points of the line"
  attr :band, :any, default: nil, doc: "the normal band, {low, high}, in the units of the values"
  attr :state, :atom, values: @states, default: :idle

  @spec measure(map()) :: Phoenix.LiveView.Rendered.t()
  def measure(assigns) do
    ~H"""
    <div id={@dom_id} class="min-w-0">
      <div class="flex items-center justify-between gap-2">
        <p class="text-xs font-medium uppercase tracking-wide text-muted">{@label}</p>
        <span id={@dom_id && @dom_id <> "-goal"} class="badge badge-ghost badge-sm">{@group}</span>
      </div>
      <p
        :if={!@measured}
        id={@dom_id && @dom_id <> "-value"}
        class="mt-1 text-2xl font-semibold text-idle"
      >
        {gettext("not measured")}
      </p>
      <p
        :if={@measured}
        id={@dom_id && @dom_id <> "-value"}
        class="mt-1 text-2xl font-semibold tabular-nums"
      >
        {@value || "–"}
      </p>
      <div :if={@measured and length(@values) > 1} class="mt-2">
        <.trend_line values={@values} band={@band} state={@state} class="h-10" />
      </div>
      <p class="text-xs text-muted">{@detail}</p>
    </div>
    """
  end

  @doc """
  A line on its grey normal band (the Dashboard's server load): the band is faint, the line is grey, and only the dot
  at the end of the line says a state. The first value is on the left. With fewer than two values it draws nothing.
  """
  attr :values, :list, required: true
  attr :band, :any, default: nil, doc: "{low, high}, in the units of the values"
  attr :state, :atom, values: @states, default: :idle
  attr :class, :any, default: "h-20"

  @spec trend_line(map()) :: Phoenix.LiveView.Rendered.t()
  def trend_line(assigns) do
    assigns = assign(assigns, :plot, plot(assigns.values, assigns.band))

    ~H"""
    <svg
      :if={@plot}
      class={["w-full", @class]}
      viewBox="0 0 300 100"
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <rect
        :if={@plot.band}
        class="fill-base-content/10"
        x="0"
        y={elem(@plot.band, 0)}
        width="300"
        height={elem(@plot.band, 1)}
      />
      <polyline
        class="fill-none stroke-muted"
        stroke-width="1.5"
        stroke-linejoin="round"
        vector-effect="non-scaling-stroke"
        points={@plot.points}
      />
      <circle
        class={fill_class(@state)}
        cx={elem(@plot.last, 0)}
        cy={elem(@plot.last, 1)}
        r="4"
        vector-effect="non-scaling-stroke"
      />
    </svg>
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

  # The points of a line on a 300 by 100 box, 4 from each side and 20 from the top and the foot: the highest value at
  # the top. The band is {y, height} on the same scale.
  defp plot(values, _band) when length(values) < 2, do: nil

  defp plot(values, band) do
    y = scale(values ++ band_values(band))
    step = 292 / (length(values) - 1)

    points =
      values
      |> Enum.with_index()
      |> Enum.map(fn {value, i} -> {round1(4 + i * step), y.(value)} end)

    %{
      points: Enum.map_join(points, " ", fn {x, y} -> "#{x},#{y}" end),
      last: List.last(points),
      band: band_box(band, y)
    }
  end

  # The y of a value: the lowest of `values` at 80, the highest at 20.
  defp scale(values) do
    {low, high} = Enum.min_max(values)
    span = if high == low, do: 1, else: high - low
    fn value -> round1(80 - (value - low) / span * 60) end
  end

  defp band_box(nil, _y), do: nil
  defp band_box({low, high}, y), do: {y.(high), round1(y.(low) - y.(high))}

  defp band_values(nil), do: []
  defp band_values({low, high}), do: [low, high]

  defp round1(number), do: Float.round(number * 1.0, 1)

  defp badge_class(:success), do: "badge-success"
  defp badge_class(:warning), do: "badge-warning"
  defp badge_class(:error), do: "badge-error"
  defp badge_class(:idle), do: "text-idle"

  defp dot_class(:success), do: "bg-success"
  defp dot_class(:warning), do: "bg-warning"
  defp dot_class(:error), do: "bg-error"
  defp dot_class(:idle), do: "bg-idle"

  defp fill_class(:success), do: "fill-success"
  defp fill_class(:warning), do: "fill-warning"
  defp fill_class(:error), do: "fill-error"
  defp fill_class(:idle), do: "fill-idle"
end
