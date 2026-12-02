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
    if walk = get_in(:sys.get_state(@state_keeper), [card, :walk]), do: walk.stage, else: :draft
  end

  @doc "The last walk of `card`: its Stage, fix and fingerprint (lib/conductor/core/lifecycle.ex); nil before any Fact."
  @spec walk(String.t()) :: map() | nil
  def walk(card), do: get_in(:sys.get_state(@state_keeper), [card, :walk])

  @doc "The Facts of `card`, by kind (`:column`, `:pull_request`): an empty map for a Card with no Facts yet."
  @spec facts(String.t()) :: map()
  def facts(card), do: get_in(:sys.get_state(@state_keeper), [card, :facts]) || %{}

  @doc "Subscribes the calling process to every Event of the EventBus; each one arrives as `{:event, event}`."
  @spec subscribe_to_events() :: :ok | {:error, term()}
  def subscribe_to_events, do: Phoenix.PubSub.subscribe(Conductor.PubSub, @events)
end
