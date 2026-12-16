defmodule ConductorWeb.LaneComponents do
  @moduledoc """
  The parts of the Engineers panel of the Progress page (conductor#453), as the Owner approved them on 2026-12-12 in
  `test/visual/designs/progress-lanes.html`: the status pill, the Lane strip, the stack of Lane cards with the open
  top card, the Graph card, the dependency tray, the Draft chips and the panel. Each has its story page in
  `storybook/screen/`. Card 427 builds the Progress page from them.

  A part reads only the assigns it is given: the page reads the facts and passes them in. Every color, radius and type
  value comes from the theme of `assets/css/app.css`. The panel is a size container: below the theme's `lanes` width
  it takes the phone layout of the mockup.

  A Card is a map that the page builds:

  - in the stack, a Lane: `:id` (a DOM-safe id), `:number` (such as `"446"` or `"platform#758"`), `:title`, `:pill`
    (`{word, kind}`, as `Conductor.Core.Stops.pill/1` gives it), `:time` (the total time, such as `"48m"`), `:eta` or
    `:waits_on` (the line after the time), `:timing` (`:on_time`, `:late` past its ETA, `:delayed` once Conductor marks
    it Delayed), `:now` and `:since` (what the Engineer does now, and for how long), `:description`, `:href`, `:pr` and
    `:pr_href`;
  - in the tray, a Graph card: `:number`, `:title`, `:pill`, and maybe `:why` (why it waits) and `:other` (the name of
    its milestone when it is not the milestone of the picked Card);
  - in the milestone graph of the tray (conductor#476), a node: `:id`, `:number`, `:title`, `:pill`, `:done` (a closed
    Card), `:picked` (the Card on top) and `:other` (the name of its milestone, for a Card outside the milestone).
  """

  use Phoenix.Component
  use Gettext, backend: ConductorWeb.Gettext

  alias ConductorWeb.LaneLayout
  alias ConductorWeb.MilestoneLayout
  alias Phoenix.LiveView.JS

  @kinds [:moving, :machine, :person, :broke, :not_running]

  # The short line of an arrow, from a Card to the middle of the gap between two columns: half of the gap's width.
  @stub "absolute top-1/2 h-[calc(var(--spacing)*0.375)] w-7 -translate-y-1/2 bg-muted @max-lanes:hidden"

  @doc """
  A status pill: a dot and a short word in the color of its kind. `fixed` gives every pill the same width, so the
  pills of a stack line up; the text stays left-aligned.
  """
  attr :word, :string, required: true
  attr :kind, :atom, values: @kinds, required: true
  attr :fixed, :boolean, default: true
  attr :dom_id, :string, default: nil, doc: "the element id of the pill, or nil for none"

  @spec status_pill(map()) :: Phoenix.LiveView.Rendered.t()
  def status_pill(assigns) do
    ~H"""
    <span
      id={@dom_id}
      class={[
        "inline-flex items-center justify-start gap-1.5 justify-self-end whitespace-nowrap rounded-field border border-current px-2.25 py-px text-xs font-medium leading-label",
        @fixed && "w-25",
        kind_class(@kind)
      ]}
    >
      <span class="size-2 flex-none rounded-full bg-current" aria-hidden="true"></span>{@word}
    </span>
    """
  end

  @doc """
  A Lane strip: the one line of a Lane card, in four columns: the number, a preview of the title, the total time
  right-aligned with the ETA, and the pill. A press brings its card to the top of the stack (`lane_stack/1`). With
  `preview` false, the title column stays empty: only the top card shows the title (the Progress page, conductor#427).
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
      class="box-border grid h-11.5 w-full cursor-pointer grid-cols-[calc(var(--spacing)*27)_minmax(0,1fr)_calc(var(--spacing)*37)_auto] items-center gap-x-3 rounded-t-box px-4 pb-[calc(var(--radius-box)-var(--spacing))] text-left hover:bg-base-300 group-data-top:hover:bg-transparent group-data-top:h-11 group-data-top:cursor-default group-data-top:pb-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent @max-lanes:grid-cols-[minmax(0,auto)_minmax(0,1fr)_calc(var(--spacing)*17)_auto] @max-lanes:gap-x-2 @max-lanes:px-3"
      aria-label={gettext("Bring %{card} to the top", card: @lane.number)}
      phx-click={bring_to_top(@stack, @lane.id, @pick)}
    >
      <span class="min-w-0 truncate font-mono text-sm text-muted group-data-top:text-base-content">
        {@lane.number}
      </span>
      <span class="min-w-0 truncate text-note text-muted group-data-top:invisible @max-lanes:invisible">
        {if @preview, do: @lane.title}
      </span>
      <.lane_time lane={@lane} dom_id={"#{@stack}-#{@lane.id}-time"} />
      <.status_pill
        word={elem(@lane.pill, 0)}
        kind={elem(@lane.pill, 1)}
        dom_id={"#{@stack}-#{@lane.id}-pill"}
      />
    </button>
    """
  end

  # The total time and the ETA: amber once the Card passes its ETA, red once Conductor marks it Delayed. On a phone the
  # ETA hides, and the total time takes the color.
  defp lane_time(assigns) do
    ~H"""
    <span
      class={[
        "grid grid-cols-[calc(var(--spacing)*14.4)_auto] items-baseline whitespace-nowrap text-note tabular-nums text-muted @max-lanes:grid-cols-[auto] @max-lanes:justify-self-end",
        timing_class(@lane[:timing])
      ]}
      title={timing_title(@lane[:timing])}
    >
      <b id={@dom_id} class="text-right font-semibold text-base-content">{@lane.time}</b>
      <span :if={eta(@lane)} class="eta @max-lanes:hidden">· {eta(@lane)}</span>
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

  # A press puts the card on top of the stack in the browser; with `pick`, the page hears of it too.
  defp bring_to_top(stack, id, pick) do
    js =
      JS.remove_attribute("data-top", to: "##{stack} > article")
      |> JS.set_attribute({"data-top", ""}, to: "##{stack}-#{id}")

    if pick, do: JS.push(js, pick, value: %{card: id}), else: js
  end

  @doc """
  The stack of Lane cards: one card per running Engineer, each a strip that overlaps the card below it. The top card
  opens: its title links to the Card, then the now line, the description and the pull request link. A press on a strip
  brings its card to the top, in the browser. With `open` set, the top card's outline runs on into the tray below it.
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
        class={[
          "group relative -mt-(--radius-box) rounded-box border border-line bg-base-100 shadow-seam",
          "data-top:z-20 data-top:order-last data-top:border-accent data-top:shadow-lift",
          @open && "data-top:rounded-b-none data-top:border-b-0"
        ]}
      >
        <.lane_strip lane={lane} stack={@id} pick={@pick} preview={@preview} />
        <div class="hidden gap-2.5 px-4 pt-1.5 pb-4.5 group-data-top:grid @max-lanes:px-3 @max-lanes:pt-1 @max-lanes:pb-3.5">
          <h3 class="m-0 text-lg font-semibold leading-label text-pretty @max-lanes:text-base">
            <a
              class="text-inherit no-underline decoration-accent underline-offset-3 hover:underline"
              href={lane.href}
              title={gettext("Open the Card")}
            >
              {lane.title}<.out_arrow />
            </a>
          </h3>
          <p id={"#{@id}-#{lane.id}-now"} class="m-0 text-sm font-semibold text-base-content">
            {lane.now}
            <span id={"#{@id}-#{lane.id}-since"} class="font-normal text-muted">
              · {gettext("for %{time}", time: lane.since)}
            </span>
          </p>
          <p class="m-0 max-w-measure text-sm leading-prose text-muted">{lane.description}</p>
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
  A Graph card: a Card of the dependency tray, with its number, its pill, its title, why it waits, and the name of
  its milestone when that is not the milestone of the picked Card. The picked Card is the `center` one. A `compact`
  card shows one line of title and no reason, for a side with many Cards.
  """
  attr :card, :map, required: true
  attr :center, :boolean, default: false
  attr :compact, :boolean, default: false

  @spec graph_card(map()) :: Phoenix.LiveView.Rendered.t()
  def graph_card(assigns) do
    ~H"""
    <div class={[
      "relative z-1 min-w-0 rounded-card border border-line bg-base-100",
      if(@compact, do: "px-2.5 py-1.5", else: "px-3 py-2"),
      @center && "max-w-70 border-2 border-accent @max-lanes:max-w-none"
    ]}>
      <div class="flex flex-wrap items-center justify-between gap-x-2 gap-y-1.5">
        <span class="whitespace-nowrap font-mono text-note text-muted">{@card.number}</span>
        <.status_pill word={elem(@card.pill, 0)} kind={elem(@card.pill, 1)} fixed={false} />
      </div>
      <p class={[
        "m-0 text-note leading-card",
        if(@compact, do: "mt-0.5 line-clamp-1", else: "mt-1 line-clamp-2")
      ]}>
        {@card.title}
      </p>
      <p
        :if={@card[:why] && not @center && not @compact}
        class="m-0 mt-1.5 line-clamp-1 text-xs font-semibold text-muted"
      >
        {@card.why}
      </p>
      <span
        :if={@card[:other]}
        data-other-milestone
        class="mt-1.5 inline-block rounded-field border border-dashed border-line px-2 text-tag tracking-wide text-muted"
        title={gettext("This Card is in another milestone")}
      >
        {@card.other}
      </span>
    </div>
    """
  end

  @doc """
  The dependency tray of the picked Card: the milestone bar along its top edge, with the milestone's name left and
  its count right, and no bar for a Card in no milestone (conductor#465); the Cards that the picked Card waits on left of it and the Cards that wait on it right, joined by
  squared arrows (`ConductorWeb.LaneLayout`); and the Draft chips of the milestone. A side with more than 5 Cards
  shows them compact. On a phone the sides stand above and below the picked Card.
  """
  attr :milestone, :map,
    required: true,
    doc:
      "`:name`, `:href`, `:closed`, `:total` and `:running` of the picked Card's milestone, or nil for a Card in none"

  attr :picked, :map, required: true, doc: "the Graph card of the picked Card, with its `:id`"
  attr :cards, :map, required: true, doc: "the Graph card of each Card id that an edge names"
  attr :edges, :list, required: true, doc: "`{waited_on, waiter}` for each pair of Card ids"
  attr :drafts, :map, default: %{ready: [], waiting: []}, doc: "the Draft chips (`draft_chips/1`)"

  attr :graph, :map,
    default: nil,
    doc:
      "the milestone graph (`milestone_graph/1`): `:milestone`, `:order`, `:nodes` and `:edges`, or nil for none"

  attr :alone, :boolean,
    default: false,
    doc: "no Lane card stands on the tray, so its outline closes"

  @spec dependency_tray(map()) :: Phoenix.LiveView.Rendered.t()
  def dependency_tray(assigns) do
    layout = LaneLayout.tray(assigns.picked.id, assigns.edges)

    assigns =
      assign(assigns,
        layout: layout,
        waits_on: for({id, piece} <- layout.waits_on, do: {Map.fetch!(assigns.cards, id), piece}),
        waited_by:
          for({id, piece} <- layout.waited_by, do: {Map.fetch!(assigns.cards, id), piece}),
        none?: layout.waits_on == [] and layout.waited_by == [],
        stub: @stub
      )

    ~H"""
    <div
      data-tray
      class={[
        "@container relative z-21 border border-accent bg-tray px-4 pt-3.5 pb-4 @max-lanes:p-3",
        if(@alone,
          do: "mt-2.5 rounded-box",
          else: "rounded-b-box [border-top-style:dashed] border-t-line"
        )
      ]}
    >
      <div
        :if={@milestone}
        class="mb-3.5 grid grid-cols-[minmax(0,1fr)_auto] items-baseline gap-x-3 gap-y-1 text-note text-muted"
      >
        <.milestone_bar milestone={@milestone} />
        <a
          data-milestone-link
          class="min-w-0 truncate font-semibold text-base-content no-underline hover:underline"
          href={@milestone.href}
        >
          {@milestone.name}
        </a>
        <span data-milestone-count class="justify-self-end whitespace-nowrap text-right">
          {gettext("%{closed} of %{total} closed · %{running} running",
            closed: @milestone.closed,
            total: @milestone.total,
            running: @milestone.running
          )}
        </span>
      </div>
      <div class={[
        "grid items-center gap-x-14 @max-lanes:grid-cols-1 @max-lanes:gap-x-0",
        if(@waits_on == [],
          do: "grid-cols-[minmax(0,auto)_minmax(0,1fr)]",
          else: "grid-cols-[minmax(0,1fr)_minmax(0,auto)_minmax(0,1fr)]"
        )
      ]}>
        <%= if @waits_on != [] do %>
          <div data-graph="waits-on" class="flex min-w-0 flex-col">
            <.graph_slot
              :for={{card, piece} <- @waits_on}
              card={card}
              piece={piece}
              side={:in}
              compact={@layout.compact_in}
            />
          </div>
          <.down_arrow />
        <% end %>
        <div class="relative flex min-w-0 flex-col">
          <div data-graph="center" class="relative">
            <%= if @waits_on != [] do %>
              <span class={["right-full", @stub]}></span>
              <span class="absolute top-1/2 right-full z-2 -translate-y-1/2 @max-lanes:hidden">
                <.arrow_head />
              </span>
            <% end %>
            <span :if={@waited_by != []} class={["left-full", @stub]}></span>
            <.graph_card card={@picked} center />
          </div>
          <span :if={@none?} class="mt-2.5 text-note italic text-muted">
            {gettext("No dependencies: nothing waits on it, and it waits on nothing.")}
          </span>
        </div>
        <%= if @waited_by != [] do %>
          <.down_arrow />
          <div data-graph="waited-by" class="flex min-w-0 flex-col">
            <.graph_slot
              :for={{card, piece} <- @waited_by}
              card={card}
              piece={piece}
              side={:out}
              compact={@layout.compact_out}
            />
          </div>
        <% end %>
      </div>
      <p :if={not @none?} class="m-0 mt-3.5 text-xs text-muted">
        {gettext("An arrow points from a Card to the Card that waits on it.")}
      </p>
      <.milestone_graph :if={@graph} {@graph} />
      <.draft_chips ready={@drafts.ready} waiting={@drafts.waiting} picked={@picked.id} />
    </div>
    """
  end

  @doc """
  The milestone graph of the tray (conductor#476): every Card of the picked Card's milestone, open and closed, with an
  arrow from each Card to each Card that waits on it, and every chain ends in one final node, the milestone, with its
  name, its count and its link. A closed Card shows as done, the picked Card has the brand outline, and a Card outside
  the milestone has a dashed outline and names its own milestone. The server places each node
  (`ConductorWeb.MilestoneLayout`); a graph wider or taller than the tray scrolls inside it.
  """
  attr :milestone, :map,
    required: true,
    doc: "`:name`, `:href`, `:closed` and `:total` of the milestone"

  attr :order, :list, required: true, doc: "the Card ids, in the order of the rows of a column"
  attr :nodes, :map, required: true, doc: "the node of each Card id"

  attr :edges, :list,
    required: true,
    doc: "`{waited_on, waiter}`, and `{card, :milestone}` for each end of a chain"

  @spec milestone_graph(map()) :: Phoenix.LiveView.Rendered.t()
  def milestone_graph(assigns) do
    assigns = assign(assigns, :wide, MilestoneLayout.wide(assigns.order, assigns.edges))

    ~H"""
    <figure data-milestone-graph class="@container m-0 mt-4">
      <figcaption class="mb-2 text-xs font-semibold text-muted">
        {gettext(
          "The whole milestone: each arrow points to the Card that waits, and every chain ends in the milestone."
        )}
      </figcaption>
      <div class="max-h-128 overflow-y-auto rounded-box border border-line bg-base-100">
        <div class="@max-lanes:hidden">
          <.graph_svg direction={@wide} {assigns} />
        </div>
        <div class="hidden @max-lanes:block">
          <.graph_svg direction={:down} {assigns} />
        </div>
      </div>
    </figure>
    """
  end

  # One drawing of the milestone graph (`ConductorWeb.MilestoneLayout`): across or in rows on a wide tray, down on a
  # phone. It shrinks to the width of its box, so the tray never scrolls sideways (conductor#453).
  defp graph_svg(assigns) do
    layout = MilestoneLayout.layout(assigns.order, assigns.edges, assigns.direction)

    assigns =
      assign(assigns,
        layout: layout,
        cards: for(id <- assigns.order, do: {assigns.nodes[id], layout.boxes[id]}),
        finish: layout.boxes[:milestone],
        done_width: round(176 * assigns.milestone.closed / max(assigns.milestone.total, 1)),
        chars:
          if(assigns.direction == :down,
            do: %{title: 19, pill: 12},
            else: %{title: 26, pill: 20}
          )
      )

    ~H"""
    <svg
      data-layout={@direction}
      width={@layout.width}
      height={@layout.height}
      viewBox={"0 0 #{@layout.width} #{@layout.height}"}
      class="block h-auto max-w-full"
      role="img"
      aria-label={gettext("Dependency graph of %{name}", name: @milestone.name)}
    >
      <defs>
        <marker
          id={"milestone-graph-arrow-#{@direction}"}
          viewBox="0 0 10 10"
          refX="9"
          refY="5"
          markerWidth="7"
          markerHeight="7"
          orient="auto-start-reverse"
        >
          <path d="M0,0 L10,5 L0,10 Z" class="fill-muted" />
        </marker>
      </defs>
      <path
        :for={{{_from, to}, d} <- @layout.paths}
        data-graph-edge
        d={d}
        marker-end={"url(#milestone-graph-arrow-#{@direction})"}
        class={[
          "fill-none stroke-thin",
          if(to == :milestone, do: "stroke-accent", else: "stroke-muted")
        ]}
      />
      <g
        :for={{card, box} <- @cards}
        data-graph-node={card.id}
        data-done={card.done}
        data-picked={card.picked}
        transform={"translate(#{box.x},#{box.y})"}
      >
        <title>{card.number} {card.title}</title>
        <rect
          width={box.w}
          height={box.h}
          rx="6"
          class={[
            if(card.done, do: "fill-base-200", else: "fill-base-100"),
            cond do
              card.picked -> "stroke-accent stroke-2"
              card.other -> "stroke-line [stroke-dasharray:4_3]"
              true -> "stroke-line"
            end
          ]}
        />
        <text x="10" y="18" class="fill-muted font-mono text-tag">{card.number}</text>
        <text
          x={box.w - 10}
          y="18"
          text-anchor="end"
          class={[
            "text-tag font-semibold",
            if(card.other, do: "fill-muted", else: ["fill-current", kind_class(elem(card.pill, 1))])
          ]}
        >
          {clip(card.other || elem(card.pill, 0), @chars.pill)}
        </text>
        <text
          x="10"
          y="36"
          class={["text-xs", if(card.done, do: "fill-muted line-through", else: "fill-base-content")]}
        >
          {clip(card.title, @chars.title)}
        </text>
      </g>
      <a data-milestone-node href={@milestone.href}>
        <g transform={"translate(#{@finish.x},#{@finish.y})"}>
          <title>{@milestone.name}</title>
          <rect width={@finish.w} height={@finish.h} rx="8" class="fill-tray stroke-accent stroke-2" />
          <text x="12" y="22" class="fill-base-content text-xs font-semibold">
            {clip(@milestone.name, 28)}
          </text>
          <text x="12" y="40" class="fill-muted text-tag">
            {gettext("%{closed} of %{total} done", closed: @milestone.closed, total: @milestone.total)}
          </text>
          <rect x="12" y="48" width="176" height="4" rx="2" class="fill-base-300" />
          <rect x="12" y="48" width={@done_width} height="4" rx="2" class="fill-accent" />
        </g>
      </a>
    </svg>
    """
  end

  # A text cut to `size` letters, with an ellipsis: an SVG text does not wrap.
  defp clip(text, size) do
    if String.length(text) > size, do: String.slice(text, 0, size - 1) <> "…", else: text
  end

  # The milestone's progress along the tray's top edge: the closed Cards in the brand green, the running ones in blue.
  defp milestone_bar(assigns) do
    total = max(assigns.milestone.total, 1)

    assigns =
      assign(assigns,
        done: percent(assigns.milestone.closed, total),
        run: percent(assigns.milestone.running, total)
      )

    ~H"""
    <svg
      data-milestone-bar
      class="absolute inset-x-0 top-0 block h-1 w-full fill-base-300"
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <rect width="100%" height="100%" />
      <rect class="fill-accent" width={"#{@done}%"} height="100%" />
      <rect class="fill-info" x={"#{@done}%"} width={"#{@run}%"} height="100%" />
    </svg>
    """
  end

  defp percent(part, total), do: Float.round(100 * part / total, 3)

  # One Card of a side of the tray: its short line into the gap, its piece of the vertical line there (`LaneLayout`),
  # and on the right side the head of its arrow. On a phone the sides stand above and below the picked Card, and one
  # arrow down joins them.
  defp graph_slot(assigns) do
    assigns = assign(assigns, stub: @stub)

    ~H"""
    <div class={["relative", if(@compact, do: "py-0.75", else: "py-1.25")]}>
      <span class={[if(@side == :in, do: "left-full", else: "right-full"), @stub]}></span>
      <span class={[
        "absolute w-[calc(var(--spacing)*0.375)] bg-muted @max-lanes:hidden",
        if(@side == :in, do: "-right-7 translate-x-1/2", else: "-left-7 -translate-x-1/2"),
        piece_class(@piece)
      ]}></span>
      <div class="relative">
        <span
          :if={@side == :out}
          class="absolute top-1/2 right-full z-2 -translate-y-1/2 @max-lanes:hidden"
        >
          <.arrow_head />
        </span>
        <.graph_card card={@card} compact={@compact} />
      </div>
    </div>
    """
  end

  # The piece of the vertical line in the gap: from the middle of the first Card to the middle of the last.
  defp piece_class(:first), do: "top-1/2 bottom-0"
  defp piece_class(:middle), do: "inset-y-0"
  defp piece_class(:last), do: "top-0 bottom-1/2"
  defp piece_class(:only), do: "hidden"

  # On a phone the sides stand above and below the picked Card: one arrow down between them.
  defp down_arrow(assigns) do
    ~H"""
    <svg class="mx-auto hidden h-6.5 w-3 @max-lanes:block" viewBox="0 0 12 26" aria-hidden="true">
      <path d="M6,0 V19" class="fill-none stroke-muted stroke-thin" />
      <path d="M1.5,18 L6,26 L10.5,18 Z" class="fill-muted" />
    </svg>
    """
  end

  defp arrow_head(assigns) do
    ~H"""
    <svg class="block size-2 fill-muted" viewBox="0 0 10 10" aria-hidden="true">
      <path d="M0,0 L10,5 L0,10 Z" />
    </svg>
    """
  end

  @doc """
  The Draft chips: the milestone's Cards that no Engineer works on yet, in two groups, the Cards ready to start and
  the Cards that wait on another Card (a dashed chip). The chip of the picked Card has the brand outline.
  """
  attr :ready, :list,
    required: true,
    doc: "the ready Cards, each with `:id`, `:number` and `:title`"

  attr :waiting, :list, required: true, doc: "the waiting Cards, as `ready`"
  attr :picked, :any, default: nil

  @spec draft_chips(map()) :: Phoenix.LiveView.Rendered.t()
  def draft_chips(assigns) do
    ~H"""
    <div
      :if={@ready != [] or @waiting != []}
      class="mt-4 grid gap-2 border-t border-dashed border-line pt-3"
    >
      <span class="text-xs font-medium uppercase tracking-wider text-muted">{gettext("Draft")}</span>
      <div class="grid gap-2.5">
        <.chip_group :if={@ready != []} label={gettext("Ready")} cards={@ready} picked={@picked} />
        <.chip_group
          :if={@waiting != []}
          label={gettext("Waiting")}
          cards={@waiting}
          picked={@picked}
          dashed
        />
      </div>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :cards, :list, required: true
  attr :picked, :any, required: true
  attr :dashed, :boolean, default: false

  defp chip_group(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center gap-1.5">
      <span class="mr-1 min-w-22 text-xs text-muted">{@label} · {length(@cards)}</span>
      <button
        :for={card <- @cards}
        type="button"
        class={[
          "inline-flex cursor-pointer items-center gap-1.5 rounded-field border px-2.5 py-0.75 font-mono text-xs hover:border-muted hover:text-base-content focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent",
          if(card.id == @picked,
            do: "border-accent text-base-content",
            else: "border-line text-muted"
          ),
          @dashed && "border-dashed"
        ]}
        title={card.title}
      >
        <span class="size-1.5 rounded-full bg-current" aria-hidden="true"></span>{card.number}
      </button>
    </div>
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

  @spec engineers_panel(map()) :: Phoenix.LiveView.Rendered.t()
  def engineers_panel(assigns) do
    ~H"""
    <section
      id={@id}
      class="@container min-w-0 rounded-box border border-line bg-base-100 p-4 font-sans text-base-content"
    >
      <header class="mb-4 grid gap-2.5 border-b border-line pb-3">
        <div class="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
          <h2 class="m-0 text-lg font-bold">{gettext("Engineers")}</h2>
          <p class="m-0 text-sm text-muted">
            {gettext("%{count} running", count: length(@lanes))}
          </p>
        </div>
      </header>
      <%= if @lanes == [] do %>
        <p class="py-6 text-center text-sm text-muted">{gettext("No cards in development")}</p>
      <% else %>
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
          <.dependency_tray :if={@tray} alone={@top == nil} {@tray} />
        </div>
      <% end %>
    </section>
    """
  end

  defp kind_class(:moving), do: "text-success"
  defp kind_class(:machine), do: "text-info"
  defp kind_class(:person), do: "text-warning"
  defp kind_class(:broke), do: "text-error"
  defp kind_class(:not_running), do: "text-idle"
end
