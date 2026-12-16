defmodule ConductorWeb.ProgressLive do
  @moduledoc """
  The Progress page, `/progress` (conductor#182; guides/architecture/ui-and-operations.md, section 2): the Owner's
  to-do list of Delays, the TechLead's list of Waits under budget, the Engineers panel, the daily burn-down of the
  roadmap milestone, and the nine Performance measures with their trend over the last 4 weeks. Its look is the
  approved screen `test/visual/designs/progress.html` (conductor#248), with the Engineers panel of the approved
  `test/visual/designs/progress-lanes.html` (v39, conductor#427).

  The Engineers panel (`ConductorWeb.LaneComponents.engineers_panel/1`) stacks one Lane card for each running Engineer.
  The Card of the lowest number is on top when the page loads. A card behind the top one shows only its strip: its
  number, its time and its status, with no title, so only the top card shows its title. A press on the strip of a card
  brings it to the top in the browser at once, and sends `pick` to the page. The tray under the stack holds one link,
  "Milestone N: <name> ›", which opens the drawer of the Card's milestone, scrolls to it and sends `pick` too
  (`ConductorWeb.ProgressRows.tray/2`, conductor#485).

  The Milestones panel (`ConductorWeb.LaneComponents.milestones_panel/1`, conductor#485) shows each open milestone in
  priority order, each in a closed drawer that holds the dependency graph of all its Cards; the picked Card has the
  brand outline in its graph. The page keeps the drawings of each graph from one read to the next while the graph
  stays the same (`ConductorWeb.ProgressRows.with_layouts/2`).

  It is a Display: it subscribes to the EventBus first, then loads its snapshot through the Queries
  (`ConductorWeb.Progress`), and loads it again at each Event, such as a `StopChanged` Event, so the Owner sees the new
  state with no reload. It reads with the Owner's Scope of the pages (`Authenticator.page_scope/0`): the page is local
  only and needs no login, and it sends no Command. When a Query fails, it keeps the last state it read and says so.
  """

  use ConductorWeb, :live_view

  import ConductorWeb.LaneComponents
  import ConductorWeb.ScreenComponents

  alias Conductor.Inputs.API.Authenticator
  alias Conductor.Runtime.EventBus
  alias ConductorWeb.Progress
  alias ConductorWeb.ProgressRows

  @impl true
  def mount(params, _session, socket) do
    if connected?(socket), do: :ok = EventBus.subscribe()

    {:ok,
     socket
     |> assign(page_title: gettext("Progress"), scope: Authenticator.page_scope())
     |> assign(menu_open: menu_open?(params))
     |> assign(data: Progress.empty(), error: false, top: nil)
     |> load()}
  end

  @impl true
  def handle_info({:event, _event}, socket), do: {:noreply, load(socket)}

  # A press on the strip of a Lane card: the event names the card by its element id.
  @impl true
  def handle_event("pick", %{"card" => id}, socket) do
    case Enum.find(socket.assigns.data.lanes, &(&1.id == id)) do
      nil -> {:noreply, socket}
      lane -> {:noreply, assign(socket, top: lane.card)}
    end
  end

  defp load(socket) do
    case Progress.load(socket.assigns.scope) do
      {:ok, data} ->
        data = ProgressRows.with_layouts(data, socket.assigns.data)
        assign(socket, data: data, error: false, top: top(data, socket.assigns.top))

      {:error, _reason} ->
        assign(socket, error: true)
    end
  end

  # The Card on top stays on top while its Engineer runs; else the Card of the lowest number comes to the top.
  defp top(%{lanes: lanes}, top) do
    cards = Enum.map(lanes, & &1.card)
    if top in cards, do: top, else: List.first(cards)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current={:progress} menu_open={@menu_open}>
      <.page data={@data} error={@error} top={@top} />
    </Layouts.app>
    """
  end

  # The page without its layout: its title and its panels for `data` (`ConductorWeb.Progress`), with the Lane card of
  # `top` on top. With `error`, it says that its source does not answer and dims the lanes, whose times are old.
  attr :data, :map, required: true
  attr :error, :boolean, default: false
  attr :top, :string, default: nil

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
    <div class="flex flex-col gap-4 px-4 pb-10 sm:px-6">
      <div class="grid gap-4 lg:grid-cols-2">
        <.to_do_list
          id="owner-to-do"
          title={gettext("Needs you")}
          count={ngettext("1 Delay", "%{count} Delays", length(@data.owner))}
          empty={gettext("Nothing needs you.")}
          items={@data.owner}
        />
        <.to_do_list
          id="tech-lead-to-do"
          title={gettext("The TechLead's list")}
          count={
            ngettext("1 Wait under budget", "%{count} Waits under budget", length(@data.tech_lead))
          }
          empty={gettext("Nothing waits.")}
          items={@data.tech_lead}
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
      />
      <.milestones_panel id="milestones" rows={@data.milestones} picked={@top} />
      <.burn_down burn_down={@data.burn_down} />
      <.panel id="performance" title={gettext("Performance")} count={gettext("the last 4 weeks")}>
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

  defp to_do_list(assigns) do
    ~H"""
    <.panel id={@id} title={@title} count={@count} empty={@empty} show_empty={@items == []}>
      <ul :if={@items != []} class="divide-y divide-line">
        <.to_do_row :for={item <- @items} {item} />
      </ul>
    </.panel>
    """
  end

  attr :burn_down, :map, default: nil

  defp burn_down(%{burn_down: nil} = assigns) do
    ~H"""
    <.panel
      id="burn-down"
      title={gettext("Burn-down")}
      count={gettext("the milestone, by day")}
      empty={
        gettext(
          "No count yet. Conductor counts the Cards of the roadmap milestone once each day, at its first Clock Fact."
        )
      }
    />
    """
  end

  defp burn_down(assigns) do
    ~H"""
    <.panel
      id="burn-down"
      title={gettext("Burn-down")}
      count={"#{@burn_down.title}, " <> gettext("by day")}
    >
      <div class="mt-4 flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <p class="text-5xl font-bold tracking-tight tabular-nums">{@burn_down.open}</p>
        <p class="text-muted">{gettext("open of %{total} Cards", total: @burn_down.total)}</p>
      </div>
      <p class="mt-1 text-sm text-muted">{@burn_down.change}</p>
      <div :if={length(@burn_down.values) > 1} class="mt-4">
        <.trend_line values={@burn_down.values} />
        <div class="flex justify-between text-xs text-muted">
          <span>{Calendar.strftime(@burn_down.first, "%b %-d")}</span><span>{gettext("Today")}</span>
        </div>
      </div>
      <table class="mt-4 w-full text-sm tabular-nums">
        <thead class="text-xs text-muted">
          <tr>
            <th class="py-1 text-left font-medium">{gettext("Date")}</th>
            <th class="py-1 text-right font-medium">{gettext("Total")}</th>
            <th class="py-1 text-right font-medium">{gettext("Closed")}</th>
            <th class="py-1 text-right font-medium">{gettext("Open")}</th>
          </tr>
        </thead>
        <tbody class="divide-y divide-line">
          <tr :for={row <- @burn_down.rows} id={"burn-down-#{row.day}"}>
            <td data-col="day" class="py-1">{Date.to_iso8601(row.day)}</td>
            <td data-col="total" class="py-1 text-right">{row.total}</td>
            <td data-col="closed" class="py-1 text-right">{row.closed}</td>
            <td data-col="open" class="py-1 text-right">{row.open}</td>
          </tr>
        </tbody>
      </table>
    </.panel>
    """
  end
end
