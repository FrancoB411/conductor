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

  @doc """
  The results of Conductor's own Commands of `card` that the StopRecorder keeps for the Stops (conductor#491): the head
  that Conductor merged and the ask to end the session; nil for none.
  """
  @spec done(String.t()) :: map() | nil
  def done(card), do: :sys.get_state(@state_keeper).stops.done[card]

  @doc """
  The newest run of a Command that moves `card`, as the StopRecorder keeps it for the Stops (conductor#496): its name,
  its time and whether it is done; nil for none.
  """
  @spec acted(String.t()) :: map() | nil
  def acted(card), do: :sys.get_state(@state_keeper).stops.acted[card]

  @doc "The time of the last `Clock` Fact: nil before the first one."
  @spec now() :: DateTime.t() | nil
  def now, do: :sys.get_state(@state_keeper).stops.now

  @doc "The last result and the failures in a row of each pull Sensor, by name, from its `SensorRead` Facts (#205)."
  @spec sensor_reads() :: %{atom() => %{failures: non_neg_integer(), result: atom()}}
  def sensor_reads, do: :sys.get_state(@state_keeper).stops.sensors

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
