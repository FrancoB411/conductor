defmodule ConductorWeb.ProgressLive do
  @moduledoc """
  The Progress page, `/progress` (conductor#182; guides/architecture/ui-and-operations.md, section 2). It shows the
  Owner's to-do list of Delays, the TechLead's list of Waits under budget, the Engineers panel and the Milestones panel.
  It shows the nine Performance measures in the sections Speed and Reliability, each as a chart of the last 24 hours
  (conductor#581, conductor#582, conductor#611, conductor#619). The section Capacity shows how full the CI places, the
  CPU, the memory and the disk are (conductor#732). Above them, one wide tile shows the Cards done on each of
  the last 30 days (conductor#733). The page head shows the count of the Cards merged
  today, from the Owner's midnight. Its look is the
  approved screen `test/visual/designs/progress.html` (conductor#248), with the Engineers panel of the approved
  `test/visual/designs/progress-lanes.html` (v39, conductor#427).

  The Engineers panel (`ConductorWeb.LaneComponents.engineers_panel/1`) stacks one Lane card for each running Engineer,
  then one for each Card of the build queue, with the pill "On deck", in Board order (conductor#575). The running Card of
  the lowest number is on top when the page loads; with no running Engineer, the head of the build queue is. A card behind the top one shows only its strip: its
  number, its time and its status, with no title, so only the top card shows its title. A press on the strip of a card
  brings it to the top in the browser at once, and sends `pick` to the page. The tray under the stack holds one link,
  "Milestone N: <name> ›", which opens the drawer of the Card's milestone, scrolls to it and sends `pick` too
  (`ConductorWeb.ProgressRows.tray/2`, conductor#485).

  The page owns the card on top (conductor#497): `pick` patches the URL to `?top=<card>`, and the page draws
  `data-top` and the tray from that one Card. So a reconnect after a deploy, or a reload, keeps the same card on top,
  and the tray always names the milestone of the card above it. The browser's own move at a press is no sticky JS
  command, so the next render of the page always wins (`ConductorWeb.LaneComponents.lane_strip/1`).

  The Milestones panel (`ConductorWeb.LaneComponents.milestones_panel/1`, conductor#485) shows each open milestone in
  priority order, each in a closed drawer that holds the dependency graph of all its Cards; the picked Card has the
  brand outline in its graph. A load draws no graph (conductor#603). After the page shows its data, it draws the graph
  of each open milestone in the background, one at a time (conductor#697): first those of the Cards in play. So a drawer
  opens with its graph. The graph of a drawer that the Owner opens goes to the front (the event `draw_graph` of the hook
  `ProgressMotion`, also when the tray's link opens it), and the drawer shows a skeleton until it arrives. The page
  keeps the drawing of each graph from one read to the next while the graph stays the same
  (`ConductorWeb.MilestoneDrawings`). Before its first load, each panel shows its skeleton, marked "Loading".
  The Milestones panel and the Shipped panel keep it until the GitHost Sensor's first read of the milestones since the
  start: before it, nobody knows whether one exists (conductor#745).

  Below it, the Shipped panel (conductor#499) shows each closed milestone, newest close first, each in a closed drawer
  with its close date and the graph that it had while it was open. The page draws that graph only when the Owner opens
  its drawer.

  Each change of the page moves into place, once, from its event (conductor#569). The hook `ProgressMotion` of
  `assets/js/progress_motion.js` sits on the block of the panels. It slides the Lane cards in front of a new or a
  merged card. It rolls each changed time and ETA, and the count of the Cards merged today. It glows each new Delay
  once. The hook's
  block holds the page head, so it rolls the count. The charts of the Performance tray draw in from the left once for
  each load, as a CSS animation (conductor#582). The motion of the approved mockup
  `test/visual/designs/progress-motion.html` sets each timing and curve, in `assets/css/progress_motion.css`.

  It is a Display: it subscribes to the EventBus first, then loads its snapshot through the Queries
  (`ConductorWeb.Progress`), and loads it again at each Event, such as a `StopChanged` Event, so the Owner sees the new
  state with no reload. It loads in the background, one load at a time, and one more load for a burst of Events
  (`ConductorWeb.LoadInBackground`, conductor#603): the first render shows the frame at once, and a slow read never
  holds a press of the Owner. It reads with the Owner's Scope of the pages (`Authenticator.page_scope/0`): the page is
  local only and needs no login, and it sends no Command. When a Query fails, it keeps the last state it read and says
  so.
  """
  # Its own work budget (conductor#611): about 1.5 times the 1,351,000 reductions of a load, with the data of 1,000 Card
  # runs and the section Capacity (conductor#732). They show the data, and then the 12 graphs of the open milestones,
  # which the page draws after it (conductor#697).
  @moduledoc work_budget: 2_000_000

  use ConductorWeb, :live_view

  import ConductorWeb.LaneComponents
  import ConductorWeb.LoadInBackground
  import ConductorWeb.ScreenComponents

  alias Conductor.Inputs.API.Authenticator
  alias Conductor.Runtime.EventBus
  alias ConductorWeb.MilestoneDrawings
  alias ConductorWeb.Progress
  alias ConductorWeb.ProgressRows

  @impl true
  def mount(params, _session, socket) do
    socket =
      socket
      |> assign(page_title: gettext("Progress"), scope: Authenticator.page_scope())
      |> assign(menu_open: menu_open?(params))
      |> assign(data: Progress.empty(), error: false, top: nil, asked: nil, loaded: false)
      |> assign(drawings: MilestoneDrawings.new())

    # The first render shows the frame at once; the connected page loads its snapshot in the background.
    if connected?(socket) do
      :ok = EventBus.subscribe()
      {:ok, load(socket)}
    else
      {:ok, socket}
    end
  end

  # The card on top comes from the URL, `?top=<card>`, while its Engineer runs. The page keeps the asked Card, so the
  # first load, which ends after this, still puts it on top.
  @impl true
  def handle_params(params, _uri, socket),
    do:
      {:noreply,
       socket
       |> assign(asked: params["top"], top: ProgressRows.top(socket.assigns.data, params["top"]))}

  @impl true
  def handle_info({:event, _event}, socket), do: {:noreply, load(socket)}

  # The page sent the data of its load to the browser before it took this message.
  def handle_info(:draw_next, socket), do: {:noreply, draw_next(socket)}

  @impl true
  def handle_async(:load, result, socket) do
    # The page draws after the render of its data, never before it (conductor#697).
    send(self(), :draw_next)
    {:noreply, socket |> loaded(result) |> load_ended(&load/1)}
  end

  # The drawing of the graph `key`, which `draw_next/1` started; then the next one. A crashed drawing, whose task logs
  # the crash, leaves its drawer on its skeleton until the next load.
  def handle_async({:draw, key}, result, socket) do
    drawings = MilestoneDrawings.drawn(socket.assigns.drawings, key, result)
    data = MilestoneDrawings.put(socket.assigns.data, drawings)
    {:noreply, socket |> assign(drawings: drawings, data: data) |> draw_next()}
  end

  # A press on the strip of a Lane card: the event names the card by its element id. The page puts the Card into its
  # URL, with no new entry in the browser's history, so a reconnect or a reload keeps it on top.
  @impl true
  def handle_event("pick", %{"card" => id}, socket) do
    case ProgressRows.pressed(socket.assigns.data, id) do
      nil -> {:noreply, socket}
      lane -> {:noreply, push_patch(socket, to: ~p"/progress?#{[top: lane.card]}", replace: true)}
    end
  end

  # The Owner opened the drawer `id` of a milestone graph (the hook `ProgressMotion`): its graph goes to the front of
  # the background drawing (conductor#603, conductor#697).
  def handle_event("draw_graph", %{"id" => id}, socket) do
    drawings = MilestoneDrawings.open(socket.assigns.drawings, id)
    {:noreply, socket |> assign(drawings: drawings) |> draw_next()}
  end

  def handle_event("close_graph", %{"id" => id}, socket),
    do: {:noreply, assign(socket, drawings: MilestoneDrawings.close(socket.assigns.drawings, id))}

  # One load at a time, in the background (`ConductorWeb.LoadInBackground`).
  defp load(socket) do
    scope = socket.assigns.scope
    load_in_background(socket, fn -> Progress.load(scope) end)
  end

  defp loaded(socket, {:ok, {:ok, data}}) do
    # The page keeps only the drawings of the graphs that it shows now.
    drawings = MilestoneDrawings.keep(socket.assigns.drawings, data)
    data = MilestoneDrawings.put(data, drawings)
    top = ProgressRows.top(data, socket.assigns.top || socket.assigns.asked)
    assign(socket, data: data, error: false, top: top, loaded: true, drawings: drawings)
  end

  # A failed Query, `{:ok, {:error, reason}}`, or a load that crashed, `{:exit, reason}`, whose task logs the crash: the
  # page keeps the state it read last.
  defp loaded(socket, _failed), do: assign(socket, error: true)

  # Draws the next graph in the background, one at a time (`ConductorWeb.MilestoneDrawings.next/2`).
  defp draw_next(socket) do
    case MilestoneDrawings.next(socket.assigns.drawings, socket.assigns.data) do
      nil ->
        socket

      {graph, key, drawings} ->
        socket
        |> assign(drawings: drawings)
        |> start_async({:draw, key}, fn -> graph_layouts(graph) end)
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current={:progress} menu_open={@menu_open}>
      <.page data={@data} error={@error} top={@top} loaded={@loaded} />
    </Layouts.app>
    """
  end

  # The page without its layout: its title and its panels for `data` (`ConductorWeb.Progress`), with the Lane card of
  # `top` on top. With `error`, it says that its source does not answer and dims the lanes, whose times are old.
  attr :data, :map, required: true
  attr :error, :boolean, default: false
  attr :top, :string, default: nil

  attr :loaded, :boolean,
    default: true,
    doc:
      "a load of the data ended; before it, the page shows its frame, and the motion hook moves nothing"

  defp page(assigns) do
    ~H"""
    <div id="progress-motion" phx-hook="ProgressMotion" data-loaded={@loaded}>
      <div class="flex flex-wrap items-end justify-between gap-x-3 pr-4 sm:pr-6">
        <.page_title title={gettext("Progress")} />
        <.merged_today count={@data.merged_today} />
      </div>
      <div :if={@error} id="progress-error" class="mx-4 mb-4 sm:mx-6">
        <.notice kind={:error}>
          {gettext(
            "Conductor cannot reach the StateKeeper. The page shows the state it read last and updates when it answers."
          )}
        </.notice>
      </div>
      <div class="flex flex-col gap-4 px-4 pb-10 sm:px-6">
        <div class="grid gap-4 lg:grid-cols-2">
          <.to_do_list
            id="owner-to-do"
            title={gettext("Needs you")}
            count={ngettext("1 Delay", "%{count} Delays", length(@data.owner))}
            empty={gettext("Nothing needs you.")}
            items={@data.owner}
            loading={!@loaded}
          />
          <.to_do_list
            id="tech-lead-to-do"
            title={gettext("The TechLead's list")}
            count={
              ngettext("1 Wait under budget", "%{count} Waits under budget", length(@data.tech_lead))
            }
            empty={gettext("Nothing waits.")}
            items={@data.tech_lead}
            loading={!@loaded}
          />
        </div>
        <.engineers_panel
          id="lanes"
          lanes={@data.lanes}
          top={@top && ProgressRows.dom(@top)}
          tray={ProgressRows.tray(@data, @top)}
          pick="pick"
          preview={false}
          stale={@error}
          loading={!@loaded}
        />
        <.milestones_panel
          id="milestones"
          rows={@data.milestones}
          picked={@top}
          loading={!@data.roadmap.read?}
        />
        <.milestones_panel
          id="shipped"
          title={gettext("Shipped")}
          count={gettext("newest first")}
          empty={gettext("No shipped milestone.")}
          rows={@data.shipped}
          shipped
          picked={@top}
          loading={!@data.roadmap.read?}
        />
        <.panel
          id="performance"
          title={gettext("Performance")}
          count={gettext("last 24 hours")}
          loading={!@loaded}
        >
          <.performance_legend />
          <div class="mt-3"><.measure {@data.cards_per_day} /></div>
          <div
            :for={{group, id, note} <- sections()}
            id={"performance-" <> id}
            class="mt-5"
          >
            <div class="mb-2.5 flex flex-wrap items-baseline gap-x-3 gap-y-1">
              <h3 class="font-bold">{group}</h3>
              <span class="text-note text-muted">{note}</span>
            </div>
            <div class="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
              <.measure :for={measure <- @data.measures} :if={measure.group == group} {measure} />
            </div>
          </div>
        </.panel>
      </div>
    </div>
    """
  end

  # The sections of the Performance tray, each with what it measures (conductor#582, conductor#732).
  defp sections,
    do: [
      {"Speed", "speed", gettext("How fast Cards reach master")},
      {"Reliability", "reliability",
       gettext("How often a Card breaks, stops or needs the Owner")},
      {"Capacity", "capacity", gettext("Why CI is slow: amber is near a budget, red is past it")}
    ]

  # The count of the Cards merged today, at the right of the page title (conductor#582, mockup item 2). The hook
  # `ProgressMotion` rolls it, as it rolls each `data-roll` text. The dot, the label and the count share one centerline
  # (conductor#667). Until the Measures Sensor's first read since the start, the count is unknown (`:loading`), and the
  # loading mark stands in for it, not 0 (conductor#685). It has no `data-roll`, so the first count shows with no roll.
  attr :count, :any, required: true, doc: "the count, or `:loading`"

  defp merged_today(assigns) do
    ~H"""
    <div
      class="mb-4 ml-4 inline-flex items-center gap-2.5 rounded-box border border-line bg-base-100 px-3.5 py-2 sm:ml-6"
      aria-live="polite"
    >
      <span class="size-2 rounded-full bg-success" aria-hidden="true"></span>
      <span class="text-tag font-medium uppercase tracking-wide text-muted">{gettext("Merged today")}</span>
      <.loading_mark :if={@count == :loading} id="merged-today" class="h-8 text-note" />
      <span
        :if={@count != :loading}
        id="merged-today"
        class="text-2xl font-bold tabular-nums"
        data-roll={@count}
      >
        {@count}
      </span>
    </div>
    """
  end

  # What the colors of a chart say.
  defp performance_legend(assigns) do
    ~H"""
    <p
      id="performance-legend"
      class="mt-2 flex flex-wrap items-center gap-x-3.5 gap-y-1 text-xs text-muted"
    >
      <span class="inline-flex items-center gap-1.5">
        <i class="h-2 w-5 rounded-xs bg-band"></i>{gettext("normal range")}
      </span>
      <span class="inline-flex items-center gap-1.5">
        <i class="size-2 rounded-full bg-success"></i>{gettext("fine")}
      </span>
      <span class="inline-flex items-center gap-1.5">
        <i class="size-2 rounded-full bg-warning"></i>{gettext("off goal")}
      </span>
      <span class="inline-flex items-center gap-1.5">
        <i class="size-2 rounded-full bg-error"></i>{gettext("far off goal")}
      </span>
      <span>{gettext(
        "line: each hour of the last 24 hours, or each of the last 30 days · now at the right"
      )}</span>
    </p>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :count, :string, required: true
  attr :empty, :string, required: true
  attr :items, :list, required: true
  attr :loading, :boolean, default: false

  defp to_do_list(assigns) do
    ~H"""
    <.panel
      id={@id}
      title={@title}
      count={@count}
      empty={@empty}
      show_empty={@items == []}
      loading={@loading}
    >
      <ul :if={@items != []} class="divide-y divide-line">
        <.to_do_row :for={item <- @items} {item} />
      </ul>
    </.panel>
    """
  end
end
