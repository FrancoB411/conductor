defmodule ConductorWeb.ProgressLive do
  @moduledoc """
  The Progress page, `/progress` (conductor#182; guides/architecture/ui-and-operations.md, section 2): the Owner's
  to-do list of Delays, the TechLead's list of Waits under budget, the Engineers panel, the Milestones panel, and
  today's six Performance measures with their line over today's hours (conductor#581). Its look is the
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
  brand outline in its graph. A load draws no graph (conductor#603): the page draws the graph of a drawer in the
  background when the Owner opens it (the event `draw_graph` of the hook `ProgressMotion`), and the drawer shows a
  skeleton until it arrives. It draws the graph of the tray's milestone too, as the tray's link opens that drawer and
  outlines the Card in it. The page keeps the drawings of each graph from one read to the next while the graph stays
  the same (`ConductorWeb.MilestoneDrawings`). Before its first load, each panel shows its skeleton, marked
  "Loading".

  Below it, the Shipped panel (conductor#499) shows each closed milestone, newest close first, each in a closed drawer
  with its close date and the graph that it had while it was open.

  Each change of the page moves into place, once, from its event (conductor#569): the hook `ProgressMotion` of
  `assets/js/progress_motion.js`, on the block of the panels, slides the Lane cards in front of a new or a merged card,
  rolls each changed time and ETA, and glows each new Delay once. The motion of the approved mockup
  `test/visual/designs/progress-motion.html` sets each timing and curve, in `assets/css/progress_motion.css`.

  It is a Display: it subscribes to the EventBus first, then loads its snapshot through the Queries
  (`ConductorWeb.Progress`), and loads it again at each Event, such as a `StopChanged` Event, so the Owner sees the new
  state with no reload. It loads in the background, one load at a time, and one more load for a burst of Events
  (`ConductorWeb.LoadInBackground`, conductor#603): the first render shows the frame at once, and a slow read never
  holds a press of the Owner. It reads with the Owner's Scope of the pages (`Authenticator.page_scope/0`): the page is
  local only and needs no login, and it sends no Command. When a Query fails, it keeps the last state it read and says
  so.
  """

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
       |> assign(asked: params["top"], top: ProgressRows.top(socket.assigns.data, params["top"]))
       |> draw_shown()}

  @impl true
  def handle_info({:event, _event}, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_async(:load, result, socket),
    do: {:noreply, socket |> loaded(result) |> load_ended(&load/1) |> draw_shown()}

  # The drawings of the graphs `keys`, which `draw_shown/1` started. A crashed drawing, whose task logs the crash, leaves
  # its drawer on its skeleton until the next load.
  def handle_async({:draw, keys}, result, socket) do
    drawings = MilestoneDrawings.drawn(socket.assigns.drawings, keys, result)
    data = MilestoneDrawings.put(socket.assigns.data, drawings)
    {:noreply, assign(socket, drawings: drawings, data: data)}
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

  # The Owner opened the drawer `id` of a milestone graph (the hook `ProgressMotion`): the page draws its graph in the
  # background (conductor#603). A closed drawer needs no drawing after the next load.
  def handle_event("draw_graph", %{"id" => id}, socket) do
    drawings = MilestoneDrawings.open(socket.assigns.drawings, id)
    {:noreply, socket |> assign(drawings: drawings) |> draw_shown()}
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

  # Draws in the background each graph that the page shows with no click: the graph of each drawer that the Owner
  # opened, and the graph of the milestone of the tray, whose link opens its drawer and outlines the Card in it. All of
  # them at once, in one task, and none that a task draws already.
  defp draw_shown(socket) do
    %{data: data, drawings: drawings, top: top} = socket.assigns

    case MilestoneDrawings.next(drawings, data, tray_drawer(data, top)) do
      {[], _keys, _drawings} ->
        socket

      {rows, keys, drawings} ->
        socket
        |> assign(drawings: drawings)
        |> start_async({:draw, keys}, fn -> MilestoneDrawings.draw(rows) end)
    end
  end

  defp tray_drawer(data, top) do
    case ProgressRows.tray(data, top) do
      %{milestone: %{drawer: drawer}} -> drawer
      _none -> nil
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
    <.page_title title={gettext("Progress")} />
    <div :if={@error} id="progress-error" class="mx-4 mb-4 sm:mx-6">
      <.notice kind={:error}>
        {gettext(
          "Conductor cannot reach the StateKeeper. The page shows the state it read last and updates when it answers."
        )}
      </.notice>
    </div>
    <div
      id="progress-motion"
      phx-hook="ProgressMotion"
      data-loaded={@loaded}
      class="flex flex-col gap-4 px-4 pb-10 sm:px-6"
    >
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
        loading={!@loaded}
      />
      <.milestones_panel
        id="shipped"
        title={gettext("Shipped")}
        count={gettext("newest first")}
        empty={gettext("No shipped milestone.")}
        rows={@data.shipped}
        picked={@top}
        loading={!@loaded}
      />
      <.panel
        id="performance"
        title={gettext("Performance")}
        count={gettext("today")}
        loading={!@loaded}
      >
        <div class="mt-4 grid gap-x-8 gap-y-6 sm:grid-cols-2 lg:grid-cols-3">
          <.measure :for={measure <- @data.measures} {measure} />
        </div>
      </.panel>
    </div>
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
