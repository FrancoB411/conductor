defmodule Conductor.Runtime.StateKeeper.CiRecorder do
  @moduledoc """
  The helper of `StateKeeper.ToDoView` that keeps the runs of CI from the `CiJobs` Facts (conductor#670), the CI
  catalog of the newest read, and the state of each signal of CI. Only the ToDoView calls it. `Conductor.Core.CiCatalog` calculates the signals from the runs, and
  `StateKeeper.CapacityRecorder` compares them with their budgets, so CI and the machines follow one rule.

  **Bound:** in memory, the runs of the last 7 days, at most 5,000 jobs (`CiCatalog.keep/2`), one entry for each
  job name of these runs, and one for each signal. After a restart the CI Sensor reads the runs again.
  """

  alias Conductor.Core.CiCatalog
  alias Conductor.Runtime.StateKeeper.CapacityRecorder

  @type t :: %{
          runs: [CiCatalog.run()],
          catalog: %{String.t() => CiCatalog.entry()},
          signals: CapacityRecorder.t()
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
  def new, do: %{runs: [], catalog: %{}, signals: %{}}

  @doc """
  What to keep after `fact`, a `CiJobs` Fact, at `now`, the time of the last Clock Fact, and the Event of the read. With
  no Clock Fact yet it keeps nothing new, and the next read tries again.
  """
  @spec put(t(), %{required(:ci_runs) => [CiCatalog.run()]}, DateTime.t() | nil) ::
          {t(), [struct()]}
  def put(kept, _fact, nil), do: {kept, []}

  def put(kept, %{ci_runs: read}, now) do
    now = DateTime.to_unix(now)
    runs = CiCatalog.keep(read ++ kept.runs, now)
    fact = %{signals: CiCatalog.signals(runs, now), missing: []}
    {signals, events} = CapacityRecorder.put(kept.signals, fact)
    {%{runs: runs, catalog: CiCatalog.catalog(runs, now), signals: signals}, events}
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
