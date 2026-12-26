defmodule Conductor.Runtime.StateKeeper.CiRecorder do
  @moduledoc """
  The helper of `StateKeeper.ToDoView` that keeps the runs of CI from the `CiJobs` Facts (conductor#670), the CI
  catalog of the newest read, and the state of each signal of CI. Only the ToDoView calls it. `Conductor.Core.CiCatalog` calculates the signals from the runs, and
  `StateKeeper.CapacityRecorder` compares them with their budgets, so CI and the machines follow one rule.

  **Bound:** in memory, the runs of the last 7 days, at most 5,000 jobs (`CiCatalog.keep/2`), one entry for each
  job name of these runs, one for each signal, and the values of the last 24 hours (conductor#732). After a restart the CI Sensor reads the runs again.
  """

  alias Conductor.Core.CiCatalog
  alias Conductor.Core.Events.MeasuresChanged
  alias Conductor.Core.Measures
  alias Conductor.Runtime.StateKeeper.CapacityRecorder

  @type t :: %{
          runs: [CiCatalog.run()],
          catalog: %{String.t() => CiCatalog.entry()},
          signals: CapacityRecorder.t(),
          hours: [map()] | nil,
          read_at: integer() | nil
        }

  @typedoc """
  What the CI Sensor must know before a read: the runs that are over, by repo and id, and their count in each repo, the
  runs that go on, and the time from which on a run counts, in Unix seconds.
  """
  @type held :: %{
          over: MapSet.t({String.t(), integer()}),
          counts: %{String.t() => pos_integer()},
          open: [CiCatalog.run()],
          since: integer()
        }

  @doc "What to keep before the first Fact."
  @spec new() :: t()
  def new, do: %{runs: [], catalog: %{}, signals: %{}, hours: nil, read_at: nil}

  @doc """
  What to keep after `fact`, a `CiJobs` Fact, at `now`, the time of the last Clock Fact, and the Events of the read. With
  no Clock Fact yet it keeps nothing new, and the next read tries again.
  """
  @spec put(t(), %{required(:ci_runs) => [CiCatalog.run()]}, DateTime.t() | nil) ::
          {t(), [struct()]}
  def put(kept, _fact, nil), do: {kept, []}

  def put(kept, %{ci_runs: read}, now) do
    at = DateTime.to_unix(now)
    runs = CiCatalog.keep(read ++ kept.runs, at)
    fact = %{signals: CiCatalog.signals(runs, at), missing: []}
    {signals, events} = CapacityRecorder.put(kept.signals, fact)

    {%{
       runs: runs,
       catalog: CiCatalog.catalog(runs, at),
       signals: signals,
       hours: CiCatalog.hours(runs, at),
       read_at: at
     }, events ++ first(kept, now)}
  end

  # The first read since the start fills the charts of CI on an open Progress page, which show that they load.
  defp first(%{hours: nil}, now), do: [%MeasuresChanged{period: Measures.today(now).period}]
  defp first(_kept, _now), do: []

  # The hours of a read that is older than this many seconds are no longer the last ones.
  @fresh 3600

  @doc """
  The last 24 hours of CI at the newest read (`Conductor.Core.CiCatalog.hours/2`, conductor#732), with `now`, the time of
  the last Clock Fact. `ci` is nil before the first read, and has no hour when the newest read is more than an hour old.
  """
  @spec hours(t(), DateTime.t() | nil) :: %{now: DateTime.t() | nil, ci: [map()] | nil}
  def hours(%{hours: hours, read_at: read_at}, now) do
    old? = read_at != nil and DateTime.to_unix(now) - read_at > @fresh
    %{now: now, ci: if(old?, do: [], else: hours)}
  end

  @doc "What the CI Sensor must know of `kept` before a read at `now`."
  @spec held(t(), DateTime.t() | nil) :: held()
  def held(%{runs: runs}, now) do
    {over, open} = Enum.split_with(runs, & &1.over?)

    %{
      over: MapSet.new(over, &{&1.repo, &1.id}),
      counts: Enum.frequencies_by(over, & &1.repo),
      open: open,
      since: if(now, do: CiCatalog.kept_since(DateTime.to_unix(now)), else: 0)
    }
  end
end
