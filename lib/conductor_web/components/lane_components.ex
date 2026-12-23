defmodule ConductorWeb.LaneComponents do
  @moduledoc """
  The parts of the Engineers panel of the Progress page (conductor#453), as the Owner approved them on 2026-12-12 in
  `test/visual/designs/progress-lanes.html`, and of the Milestones panel (conductor#485), as the Owner approved them on
  2026-12-16 in mockup version 19: the status pill, the Lane strip, the stack of Lane cards with the open top card, the
  dependency tray, the Engineers panel, the Graph card, the milestone bar, the milestone graph, the milestone drawer and
  the Milestones panel. Each has its story page in `storybook/screen/`.

  A part reads only the assigns it is given: the page reads the facts and passes them in. Every color, radius and type
  value comes from the theme of `assets/css/app.css`. The Engineers panel is a size container: below the theme's
  `lanes` width it takes the phone layout of the mockup. A milestone graph is one too: it shows the drawing of as many
  Cards in a row as its width holds (the theme's `graph-*` widths).

  A Card is a map that the page builds:

  - in the stack, a Lane: `:id` (a DOM-safe id), `:number` (the whole number, such as `"#446"` or
    `"Dendral-Platform#758"`), `:title`, `:pill` (`{word, kind}`, as `Conductor.Core.Stops.pill/1` gives it), `:acting`
    (true while Conductor runs a Command of the Card, conductor#492), `:on_deck` (true for a Card of the build queue,
    which no Engineer runs yet, conductor#575), `:time`
    (the total time, such as `"48m"`), `:eta` or `:waits_on` (the line after the time), `:timing` (`:on_time`, `:late`
    past its ETA, `:delayed` once Conductor marks it Delayed), `:href`, `:pr` and `:pr_href`;
  - in a milestone graph, a node (`ConductorWeb.MilestoneGraph`): `:id`, `:number`, `:title`, `:pill`, `:state`
    (`:running`, `:pending`, `:draft`, `:done` or `:other`), `:why` ("2 Cards wait on it", or nil) and `:other` ("Milestone 2", the
    milestone of a Card outside the drawer's, or nil).
  """

  use Phoenix.Component
  use Gettext, backend: ConductorWeb.Gettext

  import ConductorWeb.ScreenComponents, only: [loading_mark: 1, panel: 1, skeleton_bars: 1]

  alias ConductorWeb.MilestoneLayout
  alias Phoenix.LiveView.JS

  @kinds [:moving, :machine, :person, :broke, :not_running, :open]

  @doc """
  A status pill: a dot and a short word in the color of its kind. `fixed` gives every pill the same width, so the
  pills of a stack line up; the text stays left-aligned.

  While `acting` is true, Conductor runs a Command of the Card (the lane's `acting`, conductor#492): the word fades out,
  the pill folds to a circle of its own height around its dot, and the dot pulses in the accent color. When `acting`
  goes back to false, the pill extends with the word and the color of the new state. The pill reads `acting` as data,
  never a timer. The dot sits at the center of the round left end in both shapes, so it never moves: the left padding
  is (height − dot) / 2 − border. The timings are those of the approved mockup, in `assets/css/status_pill.css`.
  """
  attr :word, :string, required: true
  attr :kind, :atom, values: @kinds, required: true
  attr :fixed, :boolean, default: true

  attr :acting, :boolean,
    default: false,
    doc: "Conductor runs a Command of the Card (conductor#492)"

  attr :dom_id, :string, default: nil, doc: "the element id of the pill, or nil for none"

  attr :narrow, :boolean,
    default: false,
    doc:
      "on a phone the pill takes only its own width, so a whole Card number fits beside it (conductor#485)"

  @spec status_pill(map()) :: Phoenix.LiveView.Rendered.t()
  def status_pill(assigns) do
    ~H"""
    <span
      id={@dom_id}
      data-acting={@acting}
      class={[
        "status-pill inline-flex items-center justify-start gap-1.5 justify-self-end whitespace-nowrap rounded-field border border-current py-px pr-2.25 text-xs font-medium leading-label",
        @fixed && "w-25",
        @fixed && @narrow && "@max-lanes:w-auto",
        kind_class(@kind)
      ]}
    >
      <span class="status-pill-dot size-2 flex-none rounded-full bg-current" aria-hidden="true"></span><span class="status-pill-label">{@word}</span>
    </span>
    """
  end

  @doc """
  A Lane strip: the one line of a Lane card, in four columns: the number, a preview of the title, the total time
  right-aligned with the ETA, and the pill. A press brings its card to the top of the stack (`lane_stack/1`) in the
  browser at once; with `pick`, the page's next render decides the card on top (conductor#497). With `preview` false,
  the title column stays empty: only the top card shows the title (the Progress page, conductor#427).
  """
  attr :lane, :map, required: true
  attr :preview, :boolean, default: true, doc: "the strip shows a one-line preview of the title"
  attr :stack, :string, required: true, doc: "the id of the stack that holds the strip"

  attr :pick, :string,
    default: nil,
    doc: "the event that a press also sends to the page, with the Card's id"

  @spec lane_strip(map()) :: Phoenix.LiveView.Rendered.t()
  def lane_strip(assigns) do
    ~H"""
    <button
      type="button"
      class="box-border grid h-11.5 w-full cursor-pointer grid-cols-[auto_minmax(0,1fr)_calc(var(--spacing)*37)_auto] items-center gap-x-3 rounded-t-box px-4 pb-[calc(var(--radius-box)-var(--spacing))] text-left hover:bg-base-300 group-data-top:hover:bg-transparent group-data-top:h-11 group-data-top:cursor-default group-data-top:pb-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent @max-lanes:grid-cols-[auto_minmax(0,1fr)_auto_auto] @max-lanes:gap-x-1.5 @max-lanes:px-3"
      aria-label={gettext("Bring %{card} to the top", card: @lane.number)}
      phx-click={bring_to_top(@stack, @lane.id, @pick)}
    >
      <span class="whitespace-nowrap font-mono text-sm text-muted group-data-top:text-base-content @max-lanes:text-xs">
        {@lane.number}
      </span>
      <span class="min-w-0 truncate text-note text-muted group-data-top:invisible @max-lanes:invisible">
        {if @preview, do: @lane.title}
      </span>
      <.lane_time lane={@lane} dom_id={"#{@stack}-#{@lane.id}-time"} />
      <.status_pill
        word={elem(@lane.pill, 0)}
        kind={elem(@lane.pill, 1)}
        acting={@lane[:acting] == true}
        dom_id={"#{@stack}-#{@lane.id}-pill"}
        narrow
      />
    </button>
    """
  end

  # The total time and the ETA: amber once the Card passes its ETA, red once Conductor marks it Delayed. On a phone the
  # ETA hides, and the total time takes the color. `data-roll` holds the text, so the hook `ProgressMotion` rolls each
  # changed character from its old text (conductor#569).
  defp lane_time(assigns) do
    ~H"""
    <span
      class={[
        "grid grid-cols-[calc(var(--spacing)*14.4)_auto] items-baseline whitespace-nowrap text-note tabular-nums text-muted @max-lanes:grid-cols-[auto] @max-lanes:justify-self-end",
        timing_class(@lane[:timing])
      ]}
      title={timing_title(@lane[:timing])}
    >
      <b id={@dom_id} data-roll={@lane.time} class="text-right font-semibold text-base-content">
        {@lane.time}
      </b>
      <span
        :if={eta(@lane)}
        id={"#{@dom_id}-eta"}
        data-roll={"· " <> eta(@lane)}
        class="eta @max-lanes:hidden"
      >
        · {eta(@lane)}
      </span>
    </span>
    """
  end

  defp eta(%{waits_on: waits_on}) when is_binary(waits_on),
    do: gettext("waits on %{card}", card: waits_on)

  defp eta(%{eta: eta}) when is_binary(eta), do: gettext("ETA %{time}", time: eta)
  defp eta(_lane), do: nil

  defp timing_class(:delayed),
    do: "[&_.eta]:font-semibold [&_.eta]:text-error @max-lanes:[&_b]:text-error"

  defp timing_class(:late), do: "[&_.eta]:text-warning @max-lanes:[&_b]:text-warning"
  defp timing_class(_on_time), do: nil

  defp timing_title(:delayed), do: gettext("Delayed: well past its expected time")
  defp timing_title(:late), do: gettext("Past its ETA")
  defp timing_title(_on_time), do: nil

  # A press puts the card on top of the stack in the browser at once; with `pick`, the page hears of it too, and its
  # next render draws `data-top` again (conductor#497). The event `conductor:bring-to-top` moves `data-top` in
  # `assets/js/lane_stack.js`: no `JS.set_attribute/2` or `JS.remove_attribute/2`, as LiveView applies those again over
  # each later render, a reconnect too, so they would keep a card on top that the page no longer puts there.
  defp bring_to_top(stack, id, pick) do
    js = JS.dispatch("conductor:bring-to-top", to: "##{stack}-#{id}")
    if pick, do: JS.push(js, pick, value: %{card: id}), else: js
  end

  @doc """
  The stack of Lane cards: one card per running Engineer, each a strip that overlaps the card below it. The top card
  opens: its title links to the Card, then the now line, the description and the pull request link. A press on a strip
  brings its card to the top, in the browser, and the card glides there (`assets/js/lane_stack.js`, conductor#569).
  With `open` set, the top card's outline runs on into the tray below it. Each card holds its `data-timing`, so the
  hook `ProgressMotion` glows a card once when it becomes Delayed.
  """
  attr :id, :string, required: true
  attr :lanes, :list, required: true, doc: "the Lanes, from the bottom of the stack to the top"
  attr :top, :string, default: nil, doc: "the id of the Lane on top, or nil for none"

  attr :open, :boolean,
    default: false,
    doc: "the tray follows the stack, so the top card has no foot"

  attr :pick, :string, default: nil, doc: "the event that a press on a strip sends to the page"
  attr :preview, :boolean, default: true, doc: "each strip shows a one-line preview of its title"

  @spec lane_stack(map()) :: Phoenix.LiveView.Rendered.t()
  def lane_stack(assigns) do
    ~H"""
    <div id={@id} class="@container flex flex-col pt-(--radius-box)">
      <article
        :for={lane <- @lanes}
        id={"#{@id}-#{lane.id}"}
        data-top={lane.id == @top}
        data-timing={lane[:timing]}
        class={[
          "progress-glow group relative -mt-(--radius-box) rounded-box border border-line bg-base-100 shadow-seam",
          "data-top:z-20 data-top:order-last data-top:border-accent data-top:shadow-lift",
          @open && "data-top:rounded-b-none data-top:border-b-0"
        ]}
      >
        <.lane_strip lane={lane} stack={@id} pick={@pick} preview={@preview} />
        <div class="hidden gap-2.5 px-4 pt-1.5 pb-4.5 group-data-top:grid @max-lanes:px-3 @max-lanes:pt-1 @max-lanes:pb-3.5">
          <h3 class="m-0 line-clamp-2 text-lg font-semibold leading-label text-pretty @max-lanes:text-base">
            <a
              class="text-inherit no-underline decoration-accent underline-offset-3 hover:underline"
              href={lane.href}
              title={gettext("Open the Card")}
            >
              {lane.title}<.out_arrow />
            </a>
          </h3>
          <div :if={lane[:pr]} class="flex flex-wrap gap-4 text-sm">
            <a
              class="text-accent no-underline hover:underline"
              href={lane.pr_href}
              title={gettext("Open the pull request")}
            >
              {lane.pr}<.out_arrow />
            </a>
          </div>
        </div>
      </article>
    </div>
    """
  end

  # The small arrow of a link that leaves Conductor for the Git host.
  defp out_arrow(assigns) do
    ~H"""
    <svg
      class="ml-1 inline size-2.5 fill-none stroke-current stroke-icon opacity-70 [stroke-linecap:round] [stroke-linejoin:round]"
      viewBox="0 0 12 12"
      aria-hidden="true"
    >
      <path d="M4.5 2.5h5v5M9.5 2.5 3 9" />
    </svg>
    """
  end

  @doc """
  A Graph card: a Card of a milestone graph (conductor#485), with its number, its pill, its title, and maybe why it
  holds up work (`:why`, "2 Cards wait on it") and the name of its milestone when it is not the drawer's (`:other`,
  "Milestone 2"). Its state draws its look, as the Owner approved it on 2026-12-18 (conductor#569): Live, a running
  Card, has a green outline; Pending, an open Card in Build or Review that no Engineer works on, a solid outline in the
  text color; a Draft an outline of short dashes and wide gaps, drawn by one SVG rect; Done, a closed Card, a solid dim
  outline on a muted fill; a Card of another milestone or of none a dashed border. The `picked` Card has the brand
  outline, and `data-picked`, so the tray link outlines it once (`assets/js/progress_motion.js`). A Card with no reason
  line shows one line of title. It fills the box that the graph gives it (`graph_card_height/1`).
  """
  attr :card, :map, required: true
  attr :picked, :boolean, default: false

  @spec graph_card(map()) :: Phoenix.LiveView.Rendered.t()
  def graph_card(assigns) do
    assigns = assign(assigns, compact: assigns.card[:why] == nil)

    ~H"""
    <div
      data-graph-card
      data-state={@card.state}
      data-picked={@picked}
      class={[
        "progress-ring relative box-border h-full min-w-0 rounded-card",
        if(@compact, do: "px-2.5 py-1.5", else: "px-3 py-2"),
        if(@picked, do: "border-2 border-accent", else: "border"),
        state_class(@card.state, @card.pill, @picked)
      ]}
    >
      <svg
        :if={@card.state == :draft and not @picked}
        data-draft-dash
        class="pointer-events-none absolute inset-0 size-full"
        aria-hidden="true"
      >
        <rect
          width="100%"
          height="100%"
          class="fill-none stroke-base-content stroke-dash [rx:var(--radius-card)] [stroke-dasharray:var(--dash-draft)]"
        />
      </svg>
      <div class="flex items-center justify-between gap-x-2">
        <.card_ref number={@card.number} />
        <.status_pill word={elem(@card.pill, 0)} kind={elem(@card.pill, 1)} fixed={false} />
      </div>
      <p class={[
        "m-0 text-note leading-card",
        if(@compact, do: "mt-0.5 line-clamp-1", else: "mt-1 line-clamp-2"),
        @card.state in [:running, :pending] && "text-base-content"
      ]}>
        {@card.title}
      </p>
      <p :if={@card[:why]} data-why class="m-0 mt-1.5 line-clamp-1 text-xs font-semibold text-muted">
        {@card.why}
      </p>
      <p
        :if={@card[:other]}
        data-other-milestone
        class="m-0 mt-1 line-clamp-1 text-tag leading-4 text-muted opacity-70"
        title={gettext("This Card is in another milestone")}
      >
        {@card.other}
      </p>
    </div>
    """
  end

  # The number of a Card on one line: the name of another repo truncates, and the `#number` always shows whole, as
  # "dashboard#240" in the mockup (conductor#485).
  attr :number, :string, required: true

  defp card_ref(assigns) do
    {repo, number} = split_number(assigns.number)
    assigns = assign(assigns, repo: repo, own: number)

    ~H"""
    <span data-card-ref class="flex min-w-0 font-mono text-note text-muted" title={@number}>
      <span :if={@repo != ""} data-repo class="min-w-0 truncate">{@repo}</span>
      <span data-own class="shrink-0 whitespace-nowrap">{@own}</span>
    </span>
    """
  end

  # A Card's number always holds its `#`; the repo before it is empty for a Card of the page's repo.
  defp split_number(number) do
    [repo, n] = String.split(number, "#", parts: 2)
    {repo, "#" <> n}
  end

  # The look of a Card's state, as the mockup of 2026-12-18 draws it (conductor#569): Live green, Pending in the text
  # color, Done dim on a muted fill, a Card of another milestone dashed, and a Draft with a transparent border, as its
  # dashes are the SVG rect of `graph_card/1`.
  defp state_class(_state, _pill, true), do: "bg-base-100"

  defp state_class(:running, _pill, false),
    do: "border-(length:--border-graph) border-success bg-graph-live [&_[data-own]]:text-success"

  defp state_class(:pending, _pill, false),
    do: "border-(length:--border-graph) border-base-content bg-base-100"

  defp state_class(:done, _pill, false),
    do: "border-idle/45 bg-graph-done text-idle [&_p]:opacity-80 [&_[data-card-ref]]:text-idle"

  defp state_class(:other, _pill, false), do: "border-dashed border-line bg-base-100 text-muted"
  defp state_class(_draft, _pill, false), do: "border-transparent bg-base-100 text-muted"

  @doc """
  The height of the box of a Graph card in a milestone graph, in px (conductor#485): one line of title, or two lines
  and the reason line, and one more line for the name of another milestone. Each Card keeps this height at each width,
  so the server places each Card with no measure (`ConductorWeb.MilestoneLayout`).
  """
  @spec graph_card_height(map()) :: pos_integer()
  def graph_card_height(card) do
    base = if card[:why], do: 100, else: 58
    if card[:other], do: base + 20, else: base
  end

  @doc """
  The dependency tray under the Engineer Card on top (conductor#485): one muted link, "Milestone N: <name> ›", that
  opens the drawer of the Card's milestone in the Milestones panel, scrolls to it and sends the pick. The script
  `assets/js/progress_motion.js` stops the jump to the anchor: the drawer rolls open while the page scrolls smoothly to
  it, then the picked Card gets one outline (conductor#569). The tray of a Card in no open milestone is empty: no link
  and no text.
  """
  attr :id, :string,
    default: nil,
    doc:
      "the element id; LiveView keeps a tray with an id over a reconnect, so it slides with the Lane cards (conductor#661)"

  attr :card, :string, required: true, doc: "the element id of the Card's Lane"

  attr :milestone, :map,
    required: true,
    doc:
      "`:place`, `:name` and `:drawer` (the element id of its drawer) of the Card's milestone, or nil for none"

  attr :pick, :string, default: nil, doc: "the event that the press also sends to the page"

  @spec dependency_tray(map()) :: Phoenix.LiveView.Rendered.t()
  def dependency_tray(assigns) do
    ~H"""
    <div
      id={@id}
      data-tray
      class="@container relative z-21 rounded-b-box border border-accent border-t-line bg-tray px-4 pt-3.5 pb-4 text-note text-muted [border-top-style:dashed] @max-lanes:p-3"
    >
      <a
        :if={@milestone}
        data-milestone-link
        class="font-normal text-muted no-underline hover:text-accent focus-visible:text-accent"
        href={"##{@milestone.drawer}"}
        phx-click={@pick && JS.push(@pick, value: %{card: @card})}
      >
        {gettext("Milestone %{place}: %{name}", place: @milestone.place, name: @milestone.name)}&nbsp;›
      </a>
    </div>
    """
  end

  @doc """
  A milestone's progress as a bar (conductor#485): the closed Cards in green, the running ones in blue. It takes the
  full width of its box, 4 px thick: a drawer draws it under the name (conductor#662). An open milestone's bar shows
  each color at 80 %; a shipped milestone's bar shows its done part in a dark muted green, so it never looks active
  (conductor#667). Each color passes 3:1 against the track (kept by
  `test/conductor_web/components/milestone_bar_contrast_test.exs`).
  """
  attr :milestone, :map,
    required: true,
    doc: "`:closed`, `:total` and `:running` of the milestone"

  attr :shipped, :boolean,
    default: false,
    doc: "the milestone shipped: the Shipped panel draws it"

  @spec milestone_bar(map()) :: Phoenix.LiveView.Rendered.t()
  def milestone_bar(assigns) do
    total = max(assigns.milestone.total, 1)

    assigns =
      assign(assigns,
        done: percent(assigns.milestone.closed, total),
        run: percent(Map.get(assigns.milestone, :running, 0), total)
      )

    ~H"""
    <svg
      data-milestone-bar
      class="block h-1 w-full overflow-hidden rounded-xs fill-base-300"
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <rect width="100%" height="100%" />
      <rect
        data-bar-done
        class={if(@shipped, do: "fill-bar-shipped", else: "fill-bar-done opacity-80")}
        width={"#{@done}%"}
        height="100%"
      />
      <rect
        data-bar-run
        class="fill-info opacity-80"
        x={"#{@done}%"}
        width={"#{@run}%"}
        height="100%"
      />
    </svg>
    """
  end

  defp percent(part, total), do: Float.round(100 * part / total, 3)

  @doc """
  The dependency graph of a milestone drawer (conductor#485): every Card of the milestone, open and closed, in every
  repo, and each Card of another milestone that one of them waits on, with squared lines from each Card to the Cards
  that wait on it, and one trunk into the milestone node at the bottom. The server draws it at each width, 1 to 4 Cards
  in a row (`ConductorWeb.MilestoneLayout`), and a container query shows the one that fits: no part of it scrolls.
  """
  attr :milestone, :map, required: true, doc: "`:name` and `:href` of the milestone"
  attr :order, :list, required: true, doc: "the Card ids, in their order"

  attr :nodes, :map,
    required: true,
    doc: "the node of each Card id (`ConductorWeb.MilestoneGraph`)"

  attr :edges, :list,
    required: true,
    doc: "`{waited_on, waiter}`, and `{card, :milestone}` for each end of a chain"

  attr :picked, :string, default: nil, doc: "the id of the picked Card, the Engineer Card on top"

  attr :layouts, :list,
    default: nil,
    doc: "the drawing of each width (`graph_layouts/1`), or nil to draw them here"

  @spec milestone_graph(map()) :: Phoenix.LiveView.Rendered.t()
  def milestone_graph(assigns) do
    assigns = assign(assigns, :layouts, assigns.layouts || graph_layouts(assigns))

    ~H"""
    <figure
      data-milestone-graph
      class="@container m-0"
      aria-label={gettext("Dependency graph of %{name}", name: @milestone.name)}
    >
      <div
        :for={{slot, layout} <- @layouts}
        data-columns={slot}
        class={columns_class(slot)}
      >
        <svg
          data-graph-frame
          class={["mx-auto block overflow-visible", layout.columns == 1 && "max-w-md"]}
          width={frame_width(layout)}
          height={layout.height}
        >
          <svg
            data-graph-lines
            class="pointer-events-none overflow-visible opacity-50"
            viewBox={"0 0 #{layout.width} #{layout.height}"}
            preserveAspectRatio="none"
            width="100%"
            height="100%"
            aria-hidden="true"
          >
            <path
              :for={line <- layout.lines}
              data-graph-edge
              data-from={line.from}
              data-to={line.to}
              d={line.d}
              vector-effect="non-scaling-stroke"
              class="fill-none stroke-muted stroke-thin"
            />
          </svg>
          <g :for={head <- layout.heads} transform="translate(-4.5 -8)">
            <svg
              data-arrow-head={head.to}
              x={share(head.x, layout.width)}
              y={head.y}
              width="9"
              height="8"
              class="fill-muted opacity-50"
              viewBox="0 0 9 8"
              aria-hidden="true"
            >
              <path d="M0,0 L4.5,8 L9,0 Z" />
            </svg>
          </g>
          <svg :for={id <- @order} {place(layout.boxes[id], layout.width)} class="overflow-visible">
            <foreignObject
              data-graph-node={id}
              data-picked={id == @picked}
              width="100%"
              height="100%"
              class="overflow-visible"
            >
              <.graph_card card={@nodes[id]} picked={id == @picked} />
            </foreignObject>
          </svg>
          <svg {place(layout.milestone, layout.width)} class="overflow-visible">
            <foreignObject width="100%" height="100%" class="overflow-visible">
              <a data-milestone-node href={@milestone.href} class="block h-full no-underline">
                <span class="flex h-full items-center justify-center rounded-card border-2 border-accent bg-tray px-3 text-center text-note font-semibold text-base-content">
                  <span class="truncate">{@milestone.name}</span>
                </span>
              </a>
            </foreignObject>
          </svg>
        </svg>
      </div>
    </figure>
    """
  end

  @doc """
  The drawing of each width of a milestone graph, 1 to 4 Cards in a row (`ConductorWeb.MilestoneLayout.layouts/3`),
  from `graph`, its `:order`, `:nodes` and `:edges`, each Card at its height (`graph_card_height/1`).
  """
  @spec graph_layouts(map()) :: [{1..4, MilestoneLayout.t()}]
  def graph_layouts(%{order: order, nodes: nodes, edges: edges}),
    do: MilestoneLayout.layouts(order, edges, &graph_card_height(nodes[&1]))

  # The drawing of `columns` Cards in a row shows when the graph's width holds it, and the next one does not fit.
  defp columns_class(1), do: "@min-graph-2:hidden"
  defp columns_class(2), do: "hidden @min-graph-2:block @min-graph-3:hidden"
  defp columns_class(3), do: "hidden @min-graph-3:block @min-graph-4:hidden"
  defp columns_class(4), do: "hidden @min-graph-4:block"

  # A phone drawing takes the width of the drawer, up to a width where its Cards still read as Cards; a wider one stands
  # at its own width, in the middle. The page's policy allows no `style` attribute, so SVG attributes place each part.
  defp frame_width(%{columns: 1}), do: "100%"
  defp frame_width(layout), do: layout.width

  # The box of a node: its left edge and width as a share of the drawing's width, its top edge and height in px.
  defp place(box, width),
    do: %{x: share(box.x, width), y: box.y, width: share(box.w, width), height: box.h}

  defp share(x, width), do: "#{Float.round(100 * x / width, 4)}%"

  @doc """
  A milestone drawer of the Milestones panel (conductor#485): a head of two lines, closed by default. Line 1 holds an
  arrow, the milestone's place in the priority order, its full name, which wraps, and its done/total count on the
  right. Line 2 holds its bar (`milestone_bar/1`), from the start of the name to the right edge, so the bars of all
  the drawers of a panel start and end at the same x (conductor#662). A drawer of the Shipped panel (conductor#499) has
  no place, and shows its close date beside its count. A finished milestone that is still open has a third line, which
  names each repo that holds it open and links to its milestone there (conductor#715). Open, it shows the milestone's
  graph (`milestone_graph/1`), with no scroll box of its own. A row with `layouts: :pending` shows the skeleton of a
  graph, marked "Loading", until the page draws its graph in the background (conductor#603, conductor#697). The drawer
  keeps the state that the browser gives it when the page draws again. A press on its head rolls the graph down or up
  inside its clip, and the drawers and panels below glide in step (`assets/js/progress_motion.js`, conductor#569).
  """
  attr :row, :map,
    required: true,
    doc:
      "`:id`, `:place` (nil for none), `:name`, `:href`, `:closed`, `:total`, `:running`, `:still_open` (each `:repo` that holds the finished milestone open, with its `:url`) and `:graph` (`milestone_graph/1`), and maybe `:layouts` (`:pending` while the page draws them) and `:closed_on`"

  attr :picked, :string, default: nil, doc: "the id of the picked Card"
  attr :open, :boolean, default: false

  attr :shipped, :boolean,
    default: false,
    doc: "a drawer of the Shipped panel: a dimmed name and the shipped bar (conductor#667)"

  @spec milestone_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def milestone_drawer(assigns) do
    ~H"""
    <details
      id={@row.id}
      class="group/drawer scroll-mt-20"
      open={@open}
      phx-mounted={JS.ignore_attributes(["open"])}
    >
      <summary class={[
        "relative grid cursor-pointer list-none items-center gap-x-3 gap-y-2 pt-3 pb-4 hover:bg-base-300",
        if(@row.place,
          do: "grid-cols-[auto_auto_minmax(0,1fr)_auto]",
          else: "grid-cols-[auto_minmax(0,1fr)_auto]"
        ),
        "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent group-open/drawer:border-b group-open/drawer:border-line [&::-webkit-details-marker]:hidden"
      ]}>
        <svg
          data-disc
          class="block size-2 flex-none fill-muted transition-transform duration-(--t-expand) ease-(--ease-settle) group-open/drawer:rotate-90 motion-reduce:transition-none"
          viewBox="0 0 10 10"
          aria-hidden="true"
        >
          <path d="M0,0 L10,5 L0,10 Z" />
        </svg>
        <span :if={@row.place} data-place class="min-w-6 text-muted tabular-nums">{@row.place}.</span>
        <span
          data-name
          class={[
            "min-w-0 text-pretty",
            if(@shipped, do: "font-medium text-muted", else: "font-semibold")
          ]}
        >
          {@row.name}
        </span>
        <span class="flex gap-3 text-sm whitespace-nowrap text-muted">
          <span :if={@row[:closed_on]} data-closed-on>{@row.closed_on}</span>
          <span data-count class="tabular-nums">{@row.closed}/{@row.total}</span>
        </span>
        <%!-- Line 2: the bar, under the name and the count, at the same x on every drawer (conductor#662). --%>
        <div class="col-[-3/-1] row-start-2">
          <.milestone_bar milestone={@row} shipped={@shipped} />
        </div>
        <%!-- Line 3: why a finished milestone is still in the panel (conductor#715). --%>
        <span
          :if={@row.still_open != []}
          data-still-open
          class="col-[-3/-1] row-start-3 min-w-0 text-note text-muted wrap-anywhere"
          phx-no-format
        >{gettext("All Cards done, still open in")} <%= for {held, n} <- Enum.with_index(@row.still_open) do %>{if(n > 0, do: ", ")}<a class="text-accent no-underline hover:underline" href={held.url}>{held.repo}</a><% end %></span>
      </summary>
      <div data-drawer-clip class="overflow-clip">
        <div data-drawer class="mx-auto max-w-4xl pt-6 pb-4">
          <div
            :if={@row[:layouts] == :pending}
            data-graph-pending
            aria-busy="true"
            class="flex flex-col items-center gap-5 py-4"
          >
            <%!-- The skeleton of a graph: a row of grey Graph cards above the milestone node. --%>
            <div class="grid w-full grid-cols-2 gap-4 sm:grid-cols-3" aria-hidden="true">
              <div
                :for={_n <- 1..3}
                class="h-16 rounded-box bg-base-300 animate-pulse motion-reduce:animate-none last:max-sm:hidden"
              >
              </div>
            </div>
            <div
              class="h-10 w-40 rounded-box bg-base-300 animate-pulse motion-reduce:animate-none"
              aria-hidden="true"
            >
            </div>
            <.loading_mark />
          </div>
          <.milestone_graph
            :if={@row[:layouts] != :pending}
            {@row.graph}
            picked={@picked}
            layouts={@row[:layouts]}
          />
        </div>
      </div>
    </details>
    """
  end

  @doc """
  The Milestones panel of the Progress page (conductor#485): one closed drawer for each open milestone, in priority
  order (`milestone_drawer/1`). With no open milestone it says so. The Shipped panel (conductor#499) is the same panel
  with its own title, count and empty words, and a drawer for each closed milestone, newest close first; it passes
  `shipped`, so each bar shows the shipped green (conductor#667).
  """
  attr :id, :string, required: true
  attr :rows, :list, required: true, doc: "the rows of `milestone_drawer/1`, in their order"
  attr :title, :string, default: nil, doc: "the title of the panel; nil for \"Milestones\""

  attr :count, :string,
    default: nil,
    doc: "the words beside the title; nil for \"in priority order\""

  attr :empty, :string, default: nil, doc: "the words with no row; nil for \"No open milestone.\""

  attr :shipped, :boolean,
    default: false,
    doc: "the Shipped panel: each drawer shows the shipped bar and a dimmed name (conductor#667)"

  attr :picked, :string, default: nil, doc: "the id of the picked Card"
  attr :open, :string, default: nil, doc: "the id of a drawer that is open when the page loads"

  attr :loading, :boolean,
    default: false,
    doc: "the page loads the rows: the panel shows its skeleton"

  @spec milestones_panel(map()) :: Phoenix.LiveView.Rendered.t()
  def milestones_panel(assigns) do
    ~H"""
    <.panel
      id={@id}
      title={@title || gettext("Milestones")}
      count={@count || gettext("in priority order")}
      empty={@empty || gettext("No open milestone.")}
      show_empty={@rows == []}
      loading={@loading}
    >
      <div :if={@rows != []} class="divide-y divide-line">
        <.milestone_drawer
          :for={row <- @rows}
          row={row}
          picked={@picked}
          open={row.id == @open}
          shipped={@shipped}
        />
      </div>
    </.panel>
    """
  end

  @doc """
  The Engineers panel: its title and count, the stack of Lane cards, and the dependency tray of the picked Card. With
  no Engineer running it says so.
  """
  attr :id, :string, required: true
  attr :lanes, :list, required: true
  attr :top, :string, default: nil
  attr :tray, :map, default: nil, doc: "the assigns of `dependency_tray/1`, or nil for none"
  attr :pick, :string, default: nil, doc: "the event that a press on a strip sends to the page"
  attr :preview, :boolean, default: true, doc: "each strip shows a one-line preview of its title"

  attr :stale, :boolean,
    default: false,
    doc: "the page could not read its source, so the times are old"

  attr :loading, :boolean,
    default: false,
    doc:
      "the page loads the lanes: the panel shows its skeleton, marked \"Loading\" (conductor#603)"

  @spec engineers_panel(map()) :: Phoenix.LiveView.Rendered.t()
  def engineers_panel(assigns) do
    ~H"""
    <section
      id={@id}
      aria-busy={@loading && "true"}
      class="@container min-w-0 rounded-box border border-line bg-base-100 p-4 font-sans text-base-content"
    >
      <header class="mb-4 grid gap-2.5 border-b border-line pb-3">
        <div class="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
          <h2 class="m-0 text-lg font-bold">{gettext("Engineers")}</h2>
          <.loading_mark :if={@loading} />
          <p :if={!@loading} class="m-0 text-sm text-muted">
            {count(@lanes)}
          </p>
        </div>
      </header>
      <%= cond do %>
        <% @loading -> %>
          <.skeleton_bars />
        <% @lanes == [] -> %>
          <p class="py-6 text-center text-sm text-muted">{gettext("No cards in development")}</p>
        <% true -> %>
          <%!-- Its own stacking context: the z-index of a Lane card or the tray orders them only among each other, so
             the sticky top bar and the side drawer stay above them when the page scrolls (conductor#465). --%>
          <div class={["isolate", @stale && "opacity-60"]}>
            <.lane_stack
              id={"#{@id}-stack"}
              lanes={@lanes}
              top={@top}
              open={@tray != nil}
              pick={@pick}
              preview={@preview}
            />
            <.dependency_tray :if={@tray} id={"#{@id}-tray"} pick={@pick} {@tray} />
          </div>
      <% end %>
    </section>
    """
  end

  # The count of the running Lane cards, and of those of the build queue, `:on_deck` (conductor#575).
  defp count(lanes) do
    on_deck = length(for %{on_deck: true} <- lanes, do: true)
    running = gettext("%{count} running", count: length(lanes) - on_deck)

    if on_deck > 0,
      do: gettext("%{running}, %{count} on deck", running: running, count: on_deck),
      else: running
  end

  defp kind_class(:moving), do: "text-success"
  defp kind_class(:machine), do: "text-info"
  defp kind_class(:person), do: "text-warning"
  defp kind_class(:broke), do: "text-error"
  defp kind_class(:not_running), do: "text-idle"
  defp kind_class(:open), do: "text-base-content"
end
