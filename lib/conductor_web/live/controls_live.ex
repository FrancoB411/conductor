defmodule ConductorWeb.ControlsLive do
  @moduledoc """
  The Controls page, `/controls` (conductor#203; guides/architecture/ui-and-operations.md, section 3): the runtime
  Settings of the Engineer limit, how many Engineers run and how many Cards in Build wait, the change failure rate of
  the newest week, the last time Conductor moved the limit by that rate, and the share of the workstation that each
  Engineer takes (conductor#456; guides/architecture/capacity.md, "The Engineers share the cores").

  The page is read only, as the Owner chose on 2026-12-07. The API refuses a browser
  (guides/architecture/security-and-policy.md, section 3), so the page tells the Owner how to save a Setting through
  the API: the Command `set_setting`. The Owner can also write "set <setting> to <value>" in the TechLead chat, and
  the TechLead saves that one value on the Owner's grant (conductor#336). Each reader reads a saved Setting at its next
  pass, so Conductor does not restart. The page follows the layout of the approved screen
  `test/visual/designs/controls.html`, without its form; `test/visual/controls.spec.mjs` keeps its look.

  It reads the StateKeeper when it mounts, and again at each `BuildQueue` and `LimitChanged` Event of the EventBus, so
  it shows a saved Setting and a move of the limit within one Poller pass.
  """

  use ConductorWeb, :live_view

  import ConductorWeb.ScreenComponents

  alias Conductor.Runtime.StateKeeper

  # The topic of Conductor.Runtime.EventBus.
  @events "events"

  @impl true
  def mount(params, _session, socket) do
    if connected?(socket), do: Phoenix.PubSub.subscribe(Conductor.PubSub, @events)

    {:ok,
     socket
     |> assign(page_title: gettext("Controls"), menu_open: menu_open?(params))
     |> read()}
  end

  # The Build queue of a pass: the counts come from the Event, and the Settings from the StateKeeper.
  @impl true
  def handle_info({:event, %{waiting: waiting, running: running, limit: _limit}}, socket) do
    socket = read(socket)

    {:noreply,
     if(socket.assigns.controls,
       do: update(socket, :controls, &%{&1 | running: running, waiting: length(waiting)}),
       else: socket
     )}
  end

  def handle_info({:event, %{from: _from, to: _to, period: _period}}, socket),
    do: {:noreply, read(socket)}

  def handle_info({:event, _other}, socket), do: {:noreply, socket}

  defp read(socket) do
    case StateKeeper.controls() do
      {:ok, controls} -> assign(socket, controls: controls, error?: false)
      {:error, _reason} -> assign(socket, controls: nil, error?: true)
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex min-h-dvh flex-col bg-base-200 font-sans text-base-content antialiased">
      <.top_bar menu_open={@menu_open} />
      <%!-- The row fills the window, so the side menu reaches its foot also on a short page. --%>
      <div class="flex flex-1">
        <.side_menu current={:controls} open={@menu_open} />
        <main id="main" class="min-w-0 flex-1">
          <.page_title title={gettext("Controls")} />
          <div class="flex max-w-3xl flex-col gap-4 px-4 pb-10 sm:px-6">
            <.notice :if={@error?} kind={:error}>
              {gettext(
                "Conductor could not read the Settings: the StateKeeper did not answer. Reload the page."
              )}
            </.notice>
            <p
              :if={@controls && not @controls.saved?}
              id="start-values"
              class="rounded-box border border-line bg-base-100 px-4 py-3 text-sm text-muted"
            >
              {gettext("Conductor uses the start values until the Owner saves.")}
            </p>
            <%= if @controls do %>
              <.engineers controls={@controls} />
              <.failure_rate controls={@controls} />
              <.share controls={@controls} />
              <.how_to_save />
            <% end %>
          </div>
        </main>
      </div>
    </div>
    """
  end

  attr :controls, :map, required: true

  defp engineers(assigns) do
    ~H"""
    <.panel id="engineers" title={gettext("Engineers")}>
      <p class="mt-3 text-sm text-muted">
        {gettext(
          "How many Engineers run at one time. A Card in Build waits its turn, in Board order."
        )}
      </p>
      <div class="mt-4 flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <p id="engineers-running" class="text-4xl font-bold tabular-nums">
          {@controls.running || "–"}
        </p>
        <p class="text-muted">{queue_line(@controls)}</p>
      </div>
      <dl class="mt-4 grid gap-4 sm:grid-cols-2">
        <.setting
          id="engineer-limit"
          label={gettext("Engineer limit")}
          value={@controls.settings["max_running_cards"]}
          hint={gettext("The most Engineers that run at one time.")}
        />
        <.setting
          id="engineer-max"
          label={gettext("Maximum")}
          value={@controls.settings["max_engineers"]}
          hint={gettext("The limit never goes above it.")}
        />
      </dl>
      <p
        :if={@controls.change}
        id="limit-change"
        class="mt-4 flex items-start gap-2 text-sm text-muted"
      >
        <span class="mt-1.5 size-2 shrink-0 rounded-full bg-warning" aria-hidden="true"></span>
        {@controls.change}
      </p>
    </.panel>
    """
  end

  attr :controls, :map, required: true

  defp failure_rate(assigns) do
    ~H"""
    <.panel id="failure-rate" title={gettext("The limit follows the change failure rate")}>
      <p class="mt-3 text-sm text-muted">
        {gettext(
          "The share of merges that a fix, a revert or a failed deploy follows, over the newest saved week."
        )}
      </p>
      <div class="mt-4 flex flex-wrap items-baseline gap-x-3 gap-y-1">
        <p id="rate-now" class="text-4xl font-bold tabular-nums">{percent(@controls.percent)}</p>
        <p class="text-muted">{rate_line(@controls)}</p>
      </div>
      <dl class="mt-4 grid gap-4 sm:grid-cols-2">
        <.setting
          id="rate-low"
          label={gettext("Up below")}
          value={@controls.settings["rate_up_below"]}
          unit="%"
          hint={gettext("Under it, the limit goes up by one.")}
        />
        <.setting
          id="rate-high"
          label={gettext("Down above")}
          value={@controls.settings["rate_down_above"]}
          unit="%"
          hint={gettext("Over it, the limit goes down by one.")}
        />
      </dl>
    </.panel>
    """
  end

  attr :controls, :map, required: true

  defp share(assigns) do
    ~H"""
    <.panel id="workstation-share" title={gettext("The Engineers share the workstation")}>
      <p class="mt-3 text-sm text-muted">
        {gettext(
          "Each run of mix or make of an Engineer reads these at its start, so a saved value holds at the next run."
        )}
      </p>
      <dl class="mt-4 grid gap-4 sm:grid-cols-2">
        <.setting
          id="engineer-schedulers"
          label={gettext("Schedulers per Engineer")}
          value={@controls.settings["schedulers_per_engineer"]}
          hint={gettext("The BEAM schedulers of each Elixir run.")}
        />
        <.setting
          id="heavy-runs"
          label={gettext("Heavy runs at once")}
          value={@controls.settings["heavy_runs_at_once"]}
          hint={gettext("Precommit, baselines and browser tests of all Engineers. The others wait.")}
        />
      </dl>
    </.panel>
    """
  end

  defp how_to_save(assigns) do
    ~H"""
    <section id="how-to-save" class="rounded-box border border-line bg-base-100 p-4 text-sm sm:p-6">
      <h2 class="text-lg font-bold">{gettext("Change a Setting")}</h2>
      <p class="mt-2 text-muted">
        {gettext(
          "This page is read only. The Owner saves a Setting with the API Command set_setting, and each reader uses it at its next pass. Conductor does not restart."
        )}
      </p>
      <pre
        class="mt-3 overflow-x-auto rounded-field bg-base-200 p-3 font-mono text-xs"
        phx-no-curly-interpolation
      ><code>POST /api/commands/set_setting
    {"settings": {"max_running_cards": 4}}</code></pre>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :value, :integer, required: true
  attr :hint, :string, required: true
  attr :unit, :string, default: nil

  defp setting(assigns) do
    ~H"""
    <div class="flex flex-col gap-1.5">
      <dt class="text-sm font-medium">{@label}</dt>
      <dd id={@id} class="text-2xl font-semibold tabular-nums">
        {@value}<span :if={@unit} class="text-base text-muted">{@unit}</span>
      </dd>
      <dd class="text-sm text-muted">{@hint}</dd>
    </div>
    """
  end

  defp queue_line(%{running: nil}), do: gettext("running: Conductor has not counted them yet")

  defp queue_line(%{waiting: waiting}),
    do: ngettext("running now, 1 Card waits", "running now, %{count} Cards wait", waiting)

  defp percent(percent) when is_integer(percent), do: "#{percent}%"
  defp percent(_none), do: "–"

  # Where the rate stands against the thresholds, as the rule of the limit reads it (`EngineerLimit.side/2`).
  defp rate_line(%{side: nil}), do: gettext("not measured: no saved week has a merge yet")
  defp rate_line(%{side: :over}), do: gettext("now, over the high threshold")
  defp rate_line(%{side: :under}), do: gettext("now, under the low threshold")
  defp rate_line(%{side: :between}), do: gettext("now, between the thresholds: the limit stays")
end
