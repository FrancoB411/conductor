defmodule Conductor.StateKeeperReads do
  @moduledoc """
  The tests' reads of the StateKeeper and the EventBus: the Stage and the Facts of a Card, and the Events. No code of
  lib/ reads them yet, so they live here, not in lib/ (docs/decisions/0016-no-test-helpers-in-lib.md). The Card Query
  of the API card reads a Card through a Scope in lib/.

  It reads the state of the running StateKeeper, so a test that calls it starts the StateKeeper first.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare, top_level?: true, deps: [{Conductor, :compile}], exports: []

  @state_keeper Conductor.Runtime.StateKeeper
  # The topic of Conductor.Runtime.EventBus. A change there fails each test that waits for an Event.
  @events "events"

  @doc "The Stage of `card`: `:draft` for a Card with no Facts yet."
  @spec stage(String.t()) :: atom()
  def stage(card) do
    if walk = get_in(:sys.get_state(@state_keeper), [:cards, card, :walk]),
      do: walk.stage,
      else: :draft
  end

  @doc "The last walk of `card`: its Stage, fix and fingerprint (lib/conductor/core/lifecycle.ex); nil before any Fact."
  @spec walk(String.t()) :: map() | nil
  def walk(card), do: get_in(:sys.get_state(@state_keeper), [:cards, card, :walk])

  @doc "The Facts of `card`, by kind (`:column`, `:pull_request`): an empty map for a Card with no Facts yet."
  @spec facts(String.t()) :: map()
  def facts(card), do: get_in(:sys.get_state(@state_keeper), [:cards, card, :facts]) || %{}

  @doc "The saved result of each Check of `card`, by module: its fingerprint and its result (conductor#71)."
  @spec results(String.t()) :: map()
  def results(card), do: get_in(:sys.get_state(@state_keeper), [:cards, card, :results]) || %{}

  @doc "The time of the last `Clock` Fact: nil before the first one."
  @spec now() :: DateTime.t() | nil
  def now, do: :sys.get_state(@state_keeper).stops.now

  @doc "The last result and the failures in a row of each pull Sensor, by name, from its `SensorRead` Facts (#205)."
  @spec sensor_reads() :: %{atom() => %{failures: non_neg_integer(), result: atom()}}
  def sensor_reads, do: :sys.get_state(@state_keeper).stops.sensors

  @doc "The runs of CI that the StateKeeper keeps, the newest first (conductor#670)."
  @spec ci_runs() :: [map()]
  def ci_runs, do: :sys.get_state(@state_keeper).stops.ci.runs

  @doc "The items of the capacity signals on the to-do list of `role` (conductor#669, conductor#670)."
  @spec capacity_items(:owner | :tech_lead) :: [map()]
  def capacity_items(role) do
    {:ok, items} = GenServer.call(@state_keeper, {:to_do, role})
    for %{cause: "capacity"} = item <- items, do: item
  end

  @doc "The CI catalog of the newest read (conductor#670)."
  @spec ci_catalog() :: %{String.t() => map()}
  def ci_catalog, do: :sys.get_state(@state_keeper).stops.ci.catalog

  @doc "The state and the line of each capacity signal of the newest `CapacityRead` Fact, by its name (conductor#669)."
  @spec capacity() :: %{String.t() => map()}
  def capacity, do: :sys.get_state(@state_keeper).stops.capacity

  @doc """
  The state of the AI session `session` (a Card, or `:tech_lead`) from its hooks, as the StateKeeper keeps it: an
  `Engineer`, or nil before its first hook (conductor#121).
  """
  @spec session(String.t() | :tech_lead) :: struct() | nil
  def session(session), do: :sys.get_state(@state_keeper).stops.sessions[session]

  @doc "The Engineers of the newest `Engineers` Fact (conductor#53)."
  @spec engineers() :: [struct()]
  def engineers, do: :sys.get_state(@state_keeper).stops.engineers

  @doc """
  Puts `result` in place of the saved result of `step` for `card`, and keeps its fingerprint. A pure Check gives
  the same result each time it runs, so only a changed saved result tells a reuse from a new run.
  """
  @spec replace_result(String.t(), module(), :pass | :fail) :: :ok
  def replace_result(card, step, result) do
    _state =
      :sys.replace_state(
        @state_keeper,
        &put_in(&1, [:cards, card, :results, step, :result], result)
      )

    :ok
  end

  @doc "Subscribes the calling process to every Event of the EventBus; each one arrives as `{:event, event}`."
  @spec subscribe_to_events() :: :ok | {:error, term()}
  def subscribe_to_events, do: Phoenix.PubSub.subscribe(Conductor.PubSub, @events)
end
