defmodule ConductorWeb.LoadInBackground do
  @moduledoc """
  The one load path of a Display (conductor#603; guides/architecture/ui-and-operations.md, section 2): the page loads
  its snapshot in a task of LiveView's `start_async/3`, named `:load`, so its process stays free for each press and
  each Event. One load runs at a time: an Event during a load only marks that the page loads once more when it ends. So
  a burst of Events gives at most one more load, never one load for each Event.

  The page starts a load with `load_in_background/2` at mount and at each Event, and its `handle_async(:load, ...)`
  takes the result, then calls `load_ended/2`. The Progress and Controls pages use it.

  Each load sends the telemetry span `[:conductor, :page, :load]` with the name of its page, such as `"progress"`
  (conductor#611). LiveDashboard shows its duration, and `Conductor.Inputs.PageLoads` keeps today's durations for the
  measure "Page load (p90)".
  """

  import Phoenix.Component, only: [assign: 2]

  require Phoenix.LiveView

  @doc """
  Starts `load` in the background, when no load runs; else marks that the page loads once more when the load ends.
  """
  @spec load_in_background(Phoenix.LiveView.Socket.t(), (-> term())) ::
          Phoenix.LiveView.Socket.t()
  def load_in_background(%{assigns: %{loading?: true}} = socket, _load),
    do: assign(socket, reload?: true)

  def load_in_background(socket, load) do
    meta = %{page: page(socket.view)}

    socket
    |> assign(loading?: true, reload?: false)
    |> Phoenix.LiveView.start_async(:load, fn ->
      :telemetry.span([:conductor, :page, :load], meta, fn -> {load.(), meta} end)
    end)
  end

  # The name of the page of `view`: `ConductorWeb.ProgressLive` gives "progress".
  defp page(view),
    do:
      view
      |> Module.split()
      |> List.last()
      |> String.replace_suffix("Live", "")
      |> Macro.underscore()

  @doc """
  Ends the load of `load_in_background/2`, after the page took its result: when an Event came during the load,
  `again` starts one more load from the socket.
  """
  @spec load_ended(
          Phoenix.LiveView.Socket.t(),
          (Phoenix.LiveView.Socket.t() -> Phoenix.LiveView.Socket.t())
        ) :: Phoenix.LiveView.Socket.t()
  def load_ended(%{assigns: %{reload?: true}} = socket, again),
    do: socket |> assign(loading?: false) |> again.()

  def load_ended(socket, _again), do: assign(socket, loading?: false)
end
