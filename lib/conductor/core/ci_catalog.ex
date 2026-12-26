defmodule Conductor.Core.CiCatalog do
  @moduledoc """
  The catalog of the CI jobs (conductor#670): each job name with its budget, its run time and its queue wait, from the
  runs that the StateKeeper keeps. The functions are pure. `signals/2` gives the capacity signals of CI, which
  `Conductor.Core.Capacity` compares with their budgets, as it does for a machine.

  - **The name of a job** is its repo, its workflow and its job, such as `conductor PR QA / laws`. Two repos can have a
    job of the same name with other run times, so each has its own entry.
  - **The run time** is the 90th percentile over the last 24 hours. A job that was cancelled or skipped has none.
  - **The queue wait** of a job runs from the time it could start: the start of its run, or the end of the last job that
    it needs. A job that ran again, or whose needed jobs are not known, has none.
  - **The budget** is the fixed one of the config (`config :conductor, Conductor.Core.CiCatalog, jobs:`), in minutes, by
    the name with no repo. Every other job gets a learned budget: 1.25 times the 90th percentile of its run time over
    the last 7 days, from its 20th run on.

  A 90th percentile of fewer than 10 values is the highest value. So `signals/2` judges a job, or the queue, only from
  10 values on: one slow run gives no warning.
  """

  alias Conductor.Core.Capacity
  alias Conductor.Core.CapacityCharts
  alias Conductor.Core.Measures

  # The fixed budgets, in minutes.
  @fixed Application.compile_env!(:conductor, [__MODULE__, :jobs])

  @hour 3600
  @day 24 * @hour

  # What the StateKeeper keeps: the runs of the last 7 days, at most 5,000 jobs.
  @kept 7 * @day
  @most_jobs 5_000

  # A learned budget: its share of the 90th percentile, and the runs that it needs.
  @share 1.25
  @learned_from 20

  # The fewest values that a signal is judged from.
  @judged_from 10

  @typedoc """
  One job of a run, as the GitHost Adapter reads it, with the jobs that it needs, which the CI Sensor adds. `status` is
  `:queued` while it waits for a runner, `:blocked` while it waits for another job. `needs` names the jobs that it needs. The times are Unix seconds, nil for none. `again?` is true for a job that ran again.
  """
  @type job :: %{
          required(:name) => String.t(),
          required(:status) => :queued | :blocked | :running | :done,
          required(:conclusion) => String.t() | nil,
          required(:started_at) => integer() | nil,
          required(:ended_at) => integer() | nil,
          required(:again?) => boolean(),
          optional(:needs) => [String.t()] | :unknown
        }

  @typedoc "One run of a workflow of a repo, with its jobs. `over?` is true when each job ended."
  @type run :: %{
          required(:repo) => String.t(),
          required(:id) => integer(),
          required(:workflow) => String.t(),
          required(:created_at) => integer(),
          required(:over?) => boolean(),
          required(:jobs) => [job()],
          optional(atom()) => term()
        }

  @typedoc """
  One job name of the catalog: the kind of its budget, the budget (nil before the 20th run), the 90th percentiles of its
  run time and its queue wait over the last 24 hours (nil for none), each in minutes, and its runs in 7 days.
  """
  @type entry :: %{
          kind: :ci_job | :ci_learned,
          budget: number() | nil,
          run_time: float() | nil,
          queue_wait: float() | nil,
          runs: non_neg_integer()
        }

  @doc """
  The runs to keep of `runs` at `now`, the newest first: those of the last 7 days, at most 5,000 jobs. Of two reads of
  one run, the first one in `runs` counts.
  """
  @spec keep([run()], integer()) :: [run()]
  def keep(runs, now) do
    runs
    |> Enum.uniq_by(&{&1.repo, &1.id})
    |> Enum.filter(&(&1.created_at >= kept_since(now)))
    |> Enum.sort_by(&{&1.created_at, &1.id}, :desc)
    |> first(@most_jobs)
  end

  @doc "The first runs of `runs` that hold at most `most` jobs together. The CI Sensor bounds one read with it."
  @spec first([run], pos_integer()) :: [run]
        when run: %{required(:jobs) => list(), optional(atom()) => term()}
  def first(runs, most) do
    runs
    |> Enum.scan({nil, 0}, fn run, {_before, jobs} -> {run, jobs + length(run.jobs)} end)
    |> Enum.take_while(fn {_run, jobs} -> jobs <= most end)
    |> Enum.map(&elem(&1, 0))
  end

  @doc "The time from which on `keep/2` keeps a run at `now`, both in Unix seconds."
  @spec kept_since(integer()) :: integer()
  def kept_since(now), do: now - @kept

  @doc "The catalog of `runs` at `now`: each job name that ran in the last 7 days, with its entry."
  @spec catalog([run()], integer()) :: %{String.t() => entry()}
  def catalog(runs, now) do
    runs
    |> ran()
    |> Enum.group_by(& &1.name)
    |> Map.new(fn {name, jobs} -> {name, entry(jobs, now)} end)
  end

  defp entry([%{title: title} | _rest] = jobs, now) do
    today = Enum.filter(jobs, &(&1.ended_at > now - @day))
    fixed = @fixed[title]

    %{
      kind: if(fixed, do: :ci_job, else: :ci_learned),
      budget: fixed || learned(jobs),
      run_time: judged(Enum.map(today, & &1.took)),
      queue_wait: minutes(for(%{wait: wait} when wait != nil <- today, do: wait)),
      runs: length(jobs)
    }
  end

  defp learned(jobs) do
    if length(jobs) >= @learned_from,
      do: jobs |> Enum.map(& &1.took) |> minutes() |> Kernel.*(@share)
  end

  @doc """
  The capacity signals of CI at `now`, from `runs`, each with its one newest sample, in minutes:

  - The run time of each job of the catalog that has a budget.
  - `CI queue wait`: the 90th percentile of the queue wait of the jobs that started in the last hour.
  - `CI runner`: how long a job waits for a runner while no job runs, 0 while a job runs or none waits.
  """
  @spec signals([run()], integer()) :: [Capacity.signal()]
  def signals(runs, now) do
    jobs =
      for {name, %{budget: budget, run_time: time} = entry} <- Enum.sort(catalog(runs, now)),
          budget != nil and time != nil,
          do: %{id: "CI job " <> name, kind: entry.kind, limit: budget, samples: [{now, time}]}

    jobs ++
      queue(runs, now) ++ [%{id: "CI runner", kind: :ci_idle, samples: [{now, idle(runs, now)}]}]
  end

  @doc """
  The last 24 hours of CI at `now`, the oldest hour first (conductor#732, `Conductor.Core.CapacityCharts`):

  - `in_use`: the average number of jobs that ran at the same time.
  - `wait`: the 90th percentile of the queue wait of the jobs that started in the hour, in minutes; nil for none.

  An hour that starts before the oldest run of `runs` has neither. After a restart, the CI Sensor did not read it yet.
  """
  @spec hours([run()], integer()) :: [%{in_use: float() | nil, wait: float() | nil}]
  def hours(runs, now) do
    since = runs |> Enum.map(& &1.created_at) |> Enum.min(fn -> now end)

    jobs =
      for run <- runs,
          %{started_at: from} = job when from != nil <- run.jobs,
          do: %{from: from, to: held_until(job, now), wait: wait(job, run)}

    for back <- CapacityCharts.back(), do: hour(jobs, since, now - back * @hour)
  end

  defp hour(_jobs, since, to) when to - @hour < since, do: %{in_use: nil, wait: nil}

  defp hour(jobs, _since, to) do
    from = to - @hour
    held = Enum.sum_by(jobs, &max(min(&1.to, to) - max(&1.from, from), 0))

    started = Enum.filter(jobs, &(&1.from > from and &1.from <= to))
    waits = for %{wait: wait} when wait != nil <- started, do: wait

    %{in_use: held / @hour, wait: minutes(waits)}
  end

  # A job holds its place until its end. One that runs holds it until now.
  defp held_until(%{status: :running}, now), do: now
  defp held_until(job, _now), do: job.ended_at || job.started_at

  defp queue(runs, now) do
    waits =
      for run <- runs,
          job <- run.jobs,
          since?(job.started_at, now - @hour),
          wait = wait(job, run),
          do: wait

    if p90 = judged(waits),
      do: [%{id: "CI queue wait", kind: :ci_queue, samples: [{now, p90}]}],
      else: []
  end

  defp since?(at, from), do: at != nil and at > from

  # The minutes that the oldest job of the queue waits while the runner runs nothing: 0 while a job runs.
  defp idle(runs, now) do
    jobs = for run <- runs, job <- run.jobs, do: {job, run}
    running? = Enum.any?(jobs, fn {job, _run} -> job.status == :running end)
    if running?, do: 0.0, else: waits(queued_at(jobs), jobs, now)
  end

  # The time since which each job of the queue waits.
  defp queued_at(jobs) do
    for {%{status: :queued, again?: false} = job, run} <- jobs,
        do: ready_at(job, run) || run.created_at
  end

  # A runner that just ended a job takes the next one, so the time runs from the end of the last job at the earliest. A
  # job that ended with no start, such as one that a push cancelled in the queue, says nothing of the runner.
  defp waits([], _jobs, _now), do: 0.0

  defp waits(queued_at, jobs, now) do
    ends =
      for {%{started_at: from, ended_at: to}, _run} when from != nil and to != nil <- jobs, do: to

    max(now - Enum.max([Enum.min(queued_at) | ends]), 0) / 60
  end

  # Each job of `runs` that ran to its end, with its name in the catalog, its run time and its queue wait in seconds.
  defp ran(runs) do
    for run <- runs,
        %{status: :done, started_at: from, ended_at: to} = job <- run.jobs,
        from != nil and to != nil and job.conclusion not in ["cancelled", "skipped"],
        title = "#{run.workflow} / #{job.name}",
        do: %{
          title: title,
          name: "#{run.repo} #{title}",
          ended_at: to,
          took: max(to - from, 0),
          wait: wait(job, run)
        }
  end

  # The seconds from the time that `job` could start to its start; nil when one of the two is not known.
  defp wait(%{started_at: from, again?: false} = job, run) when from != nil do
    if ready = ready_at(job, run), do: max(from - ready, 0)
  end

  defp wait(_job, _run), do: nil

  # The time that `job` could start: the start of its run, or the end of the last job that it needs; nil when a needed
  # job is not known. A needed job with a matrix runs as `<name> (<values>)`.
  defp ready_at(%{needs: :unknown}, _run), do: nil

  defp ready_at(%{needs: needs}, run) do
    ends = for need <- needs, do: for(job <- run.jobs, named?(job, need), do: job.ended_at || 0)
    if [] not in ends, do: Enum.max([run.created_at | List.flatten(ends)])
  end

  defp named?(%{name: name}, need), do: name == need or String.starts_with?(name, need <> " (")

  # The same as `minutes/1`, but nil for too few values to judge.
  defp judged(seconds), do: if(length(seconds) >= @judged_from, do: minutes(seconds))

  # The 90th percentile of `seconds`, in minutes; nil for none.
  defp minutes([]), do: nil
  defp minutes(seconds), do: Measures.p90(seconds) / 60
end
