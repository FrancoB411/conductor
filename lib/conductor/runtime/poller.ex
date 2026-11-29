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
end
