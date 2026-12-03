defmodule Conductor.Runtime.Poller do
  @moduledoc """
  Runs one job again and again at an interval, on the `Periodic` library (guides/architecture/modules.md, section 6
  item 7). The first run starts at once. A tick that comes while the last run still goes is skipped, never stacked
  (`on_overlap: :ignore`), so one run goes at a time.

  The app starts one Poller, which runs the board reconcile (`Conductor.Inputs.Sensors.Board.read_all/0`), when config
  enables it (`config :conductor, Conductor.Runtime.Poller, enabled: true, every: 10_000`). Production enables it with
  `BOARD_POLLER_ENABLED=true`; a PR preview, dev and the tests do not, so no other copy of Conductor acts on the Board.
  """

  @doc """
  The child spec of a Poller that runs `run` every `every` milliseconds. `name`, `telemetry_id` and `mode` (`:manual`
  in a test, which ticks it with `Periodic.Test`) go to `Periodic` as they are.
  """
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) do
    name = Keyword.get(opts, :name, __MODULE__)

    opts
    |> Keyword.take([:run, :every, :telemetry_id, :mode])
    |> Keyword.merge(name: name, id: name, initial_delay: 0, on_overlap: :ignore)
    |> Periodic.child_spec()
  end

  @doc "The Poller that runs `run` at the interval of `config`, in a list; an empty list when `config` does not enable it."
  @spec children((-> term()), keyword()) :: [Supervisor.child_spec()]
  def children(run, config) do
    if Keyword.get(config, :enabled, false),
      do: [child_spec(run: run, every: Keyword.fetch!(config, :every))],
      else: []
  end

  @doc """
  Waits until `check` (zero arity, gives `:ok` or `{:error, why}`) holds, or `:limit` milliseconds, counted from this
  call, end: `:ok`, or `{:error, why}` with the reason of the last try. `:every` is the pause between two tries.

  The first try runs at once, so one try ends before the limit can end the wait; with a `:limit` of 0 or less it is
  the only try. Each try runs in the caller, and the two timers of a wait send their message to the caller only. A
  check that raises gives `{:error, message}`.

      iex> Conductor.Runtime.Poller.wait_until(fn -> :ok end, every: 10, limit: 1_000)
      :ok
      iex> Conductor.Runtime.Poller.wait_until(fn -> {:error, "not yet"} end, every: 10, limit: 0)
      {:error, "not yet"}
  """
  @spec wait_until((-> :ok | {:error, term()}), keyword()) :: :ok | {:error, term()}
  def wait_until(check, opts) do
    limit = Keyword.fetch!(opts, :limit)

    if limit <= 0 do
      try_check(check)
    else
      ref = make_ref()
      timer = Process.send_after(self(), {:limit, ref}, limit)
      result = tries(check, ref, Keyword.fetch!(opts, :every))
      Process.cancel_timer(timer)
      flush(ref)
      result
    end
  end

  defp tries(check, ref, every) do
    case try_check(check) do
      :ok ->
        :ok

      {:error, why} ->
        next = Process.send_after(self(), {:next, ref}, every)

        receive do
          {:next, ^ref} ->
            tries(check, ref, every)

          {:limit, ^ref} ->
            Process.cancel_timer(next)
            {:error, why}
        end
    end
  end

  defp try_check(check) do
    check.()
  rescue
    e -> {:error, Exception.message(e)}
  end

  # Takes out of the mailbox the messages that a wait leaves there: its limit and its next try. It waits for nothing.
  defp flush(ref) do
    receive do
      {:limit, ^ref} -> flush(ref)
      {:next, ^ref} -> flush(ref)
    after
      0 -> :ok
    end
  end
end
