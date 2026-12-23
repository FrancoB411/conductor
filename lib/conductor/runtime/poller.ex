defmodule Conductor.Runtime.Poller do
  @moduledoc """
  Runs one job again and again at an interval, on the `Periodic` library (guides/architecture/modules.md, section 6
  item 7). The first run starts at once, or after `first` milliseconds. A tick that comes while the last run still goes
  is skipped, never stacked (`on_overlap: :ignore`), so one run goes at a time.

  The app starts one Poller for each Sensor (`Conductor.Inputs.PollerPass`, conductor#205) when config enables them
  (`config :conductor, Conductor.Runtime.Poller, enabled: true`). Production enables them with
  `BOARD_POLLER_ENABLED=true`; a PR preview, dev and the tests do not, so no other copy of Conductor acts on the Board.
  """

  @doc """
  The child spec of a Poller that runs `run` every `every` milliseconds, the first time after `first` milliseconds
  (0 when not given). `name`, `telemetry_id`, `timeout` (the time limit of one run, in milliseconds; none when not
  given) and `mode` (`:manual` in a test, which ticks it with `Periodic.Test`) go to `Periodic` as they are.

  With `retry` in milliseconds, a run that fails runs again after `retry`, not after `every` (conductor#722). A run
  fails when its process crashes, exits with a reason, or passes `timeout`. The Poller then ticks every `retry`, and
  after a run that succeeds it skips the ticks up to `every`, which is a multiple of `retry`.
  """
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) do
    name = Keyword.get(opts, :name, __MODULE__)

    opts
    |> with_retry(opts[:retry])
    |> Keyword.take([:run, :every, :when, :telemetry_id, :timeout, :mode])
    |> Keyword.merge(
      name: name,
      id: name,
      initial_delay: Keyword.get(opts, :first, 0),
      on_overlap: :ignore
    )
    |> Periodic.child_spec()
  end

  defp with_retry(opts, nil), do: opts

  # `skips` counts the ticks left to skip. Only a run that succeeds sets it, so each tick after a failed run runs.
  defp with_retry(opts, retry) do
    skips = :counters.new(1, [])
    run = Keyword.fetch!(opts, :run)
    pause = div(Keyword.fetch!(opts, :every), retry) - 1

    Keyword.merge(opts,
      every: retry,
      run: fn ->
        run.()
        :counters.put(skips, 1, pause)
      end,
      when: fn -> run_now?(skips) end
    )
  end

  # Whether this tick runs the job; else it takes one tick off `skips`. `Periodic` calls it in the process of the
  # Poller. The first tick of that process always runs, also after a supervisor started the Poller again.
  defp run_now?(skips) do
    first? = Process.put({__MODULE__, :ticked}, true) == nil

    if first?, do: :counters.put(skips, 1, 0)
    left = :counters.get(skips, 1)
    if left > 0, do: :counters.sub(skips, 1, 1)
    left == 0
  end

  @doc """
  Waits until `check` (zero arity, gives `:ok` or `{:error, why}`) holds, or `:limit` milliseconds, counted from this
  call, end: `:ok`, or `{:error, why}` with the reason of the last try. `:every` is the pause between two tries.

  The first try runs at once, so one try ends before the limit can end the wait; with a `:limit` of 0 or less it is
  the only try. Each try runs in the caller, and the last pause ends at the limit, so the wait sends no message and
  keeps no timer. A check that raises crashes the caller.

      iex> Conductor.Runtime.Poller.wait_until(fn -> :ok end, every: 10, limit: 1_000)
      :ok
      iex> Conductor.Runtime.Poller.wait_until(fn -> {:error, "not yet"} end, every: 10, limit: 0)
      {:error, "not yet"}
  """
  @spec wait_until((-> :ok | {:error, term()}), keyword()) :: :ok | {:error, term()}
  def wait_until(check, opts) do
    deadline = System.monotonic_time(:millisecond) + Keyword.fetch!(opts, :limit)
    tries(check, deadline, Keyword.fetch!(opts, :every))
  end

  # A check that raises crashes the caller, as any error that the check does not give as `{:error, why}`.
  defp tries(check, deadline, every) do
    with {:error, why} <- check.() do
      case deadline - System.monotonic_time(:millisecond) do
        left when left > 0 ->
          Process.sleep(min(every, left))
          tries(check, deadline, every)

        _none ->
          {:error, why}
      end
    end
  end
end
