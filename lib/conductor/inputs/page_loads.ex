defmodule Conductor.Inputs.PageLoads do
  @moduledoc """
  Keeps the duration of each page load of today, by the hour, for the measure "Page load (p90)" (conductor#611;
  `Conductor.Core.Measures`). The background load of each page sends the telemetry span `[:conductor, :page, :load]`
  (`ConductorWeb.LoadInBackground`). The app attaches `handle_event/4` to its end once, at its start, with the Clock as
  the handler's config. The handler takes the time from the Clock and sends the duration to this process. The Measures
  Sensor reads the durations of its period with `between/2`.

  The durations live in memory only: a restart loses the loads of today before it, and the tray shows the hours after
  it. Each copy of Conductor keeps the loads of the pages that it serves.

  **Bound:** at most 500 durations for each hour of today, the newest ones: 12,000 for a day of 24 hours, and 12,500
  for a day of 25 hours at a summer-time switch.

  **Remover:** the first load of a new day of the Owner drops each hour of the day before. A new load of a full hour
  drops its oldest duration.
  """

  use GenServer

  alias Conductor.Core.OwnerTime
  alias Conductor.Inputs.Sensors.Clock

  @per_hour 500

  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_arg), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc """
  Attaches `handle_event/4` to the end of each page load. The app attaches it once at its start; a second call
  changes nothing.
  """
  @spec attach() :: :ok
  def attach do
    case :telemetry.attach(
           __MODULE__,
           [:conductor, :page, :load, :stop],
           &__MODULE__.handle_event/4,
           &Clock.now/0
         ) do
      :ok -> :ok
      {:error, :already_exists} -> :ok
    end
  end

  @doc """
  Records the duration of one page load that ended now, by `now`, the Clock's `now/0` in Unix seconds. It never waits,
  so a page load never waits on it.
  """
  @spec handle_event([atom()], map(), map(), (-> integer())) :: :ok
  def handle_event(_event, %{duration: duration}, _meta, now) do
    seconds = System.convert_time_unit(duration, :native, :microsecond) / 1_000_000
    GenServer.cast(__MODULE__, {:record, DateTime.from_unix!(now.()), seconds})
  end

  @doc """
  Each page load that ended from `from` (included) to `to` (excluded), as `{at, seconds}`, the oldest hour first. The
  time of a load is the start of its hour. `{:error, reason}` when the process does not answer.
  """
  @spec between(DateTime.t(), DateTime.t()) ::
          {:ok, [{DateTime.t(), number()}]} | {:error, term()}
  def between(from, to) do
    {:ok, GenServer.call(__MODULE__, {:between, from, to})}
  catch
    :exit, reason -> {:error, {:exit, reason}}
  end

  @impl true
  def init(nil), do: {:ok, %{day: nil, hours: %{}}}

  @impl true
  def handle_cast({:record, at, seconds}, state) do
    day = OwnerTime.today(at)
    hours = if day == state.day, do: state.hours, else: %{}
    hour = DateTime.to_unix(at) |> div(3600) |> Kernel.*(3600)

    hours =
      Map.update(hours, hour, [seconds], fn newest_first ->
        Enum.take([seconds | newest_first], @per_hour)
      end)

    {:noreply, %{day: day, hours: hours}}
  end

  @impl true
  def handle_call({:between, from, to}, _from, state) do
    {from, to} = {DateTime.to_unix(from), DateTime.to_unix(to)}

    loads =
      for {hour, newest_first} <- Enum.sort(state.hours),
          hour >= from and hour < to,
          seconds <- Enum.reverse(newest_first),
          do: {DateTime.from_unix!(hour), seconds}

    {:reply, loads, state}
  end
end
