defmodule Conductor.Runtime.StateKeeper do
  @moduledoc """
  Records every Fact of each Card and calculates its Stage (guides/architecture/loop-and-state.md, section 4). When a
  Fact changes the walk of a Card's Transitions, the StateKeeper publishes one `CardChanged` Event on the EventBus.
  It changes nothing in the OutsideWorld (guides/architecture/boundary.md, rule 6).

  From each `PullRequest` Fact it records the `FailedCommits` of the Card: the commits on which CI failed. When CI fails
  on a new commit, it publishes the Event too, with no change of the walk, so the CommandPicker can pick the FreshStart
  (conductor#33).

  It keeps the saved result of each CheckStep of a Card in memory, with the fingerprint of the Facts the CheckStep
  read, and reuses it while that fingerprint stays the same (conductor#71). A restart runs each CheckStep again.

  It saves the Facts of each open Card in the `card_states` table, and reads them back when it starts, so a restart
  publishes no Event for a Card whose Facts did not change (docs/decisions/0011-facts-in-sqlite.md).

  It records the Stops of each Card in the `stops` table, through its helper `StateKeeper.StopRecorder` (conductor#53;
  docs/decisions/0026-record-stops-before-checks.md). It keeps the newest `Engineers` Fact, and at each `Clock` Fact
  the helper writes the Stops at that time. The StateKeeper replies to the `Clock` Fact first and writes the Stops
  after the reply, so the Poller pass does not wait for the writes. A later call waits in the StateKeeper's queue until
  the writes end, so a read of the Stops sees them; so the writes of one pass must end within the pass interval plus
  the 5-second call timeout (docs/decisions/0026-record-stops-before-checks.md, item 4). A Stop puts nothing in the Facts of a
  Card and publishes no Event, so it starts no Command.
  """

  use GenServer

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts
  alias Conductor.Core.Lifecycle
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper.StopRecorder
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo

  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_arg), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc """
  The number of move Card Commands that ObanUniqueJob keeps in the old form and has not run yet: kept before
  conductor#64, with the column only in the fingerprint. The StateKeeper reads it from Oban's jobs table, as the
  store's only reader (guides/architecture/boundary.md, rule 11). When it is 0, conductor#79 removes the old form.
  """
  # shortcut: old-form move Card Commands, removed by conductor#79
  @spec old_form_moves() :: non_neg_integer()
  def old_form_moves do
    Repo.one(
      from(job in "oban_jobs",
        where:
          job.worker == "Conductor.Runtime.ObanUniqueJob" and
            job.state not in ["completed", "discarded", "cancelled"] and
            fragment("json_extract(?, '$.command') = 'move_card'", job.args) and
            fragment("json_extract(?, '$.column') IS NULL", job.args),
        select: count()
      )
    )
  end

  @doc """
  The Stops of `card`, the oldest start first, with the open Stop last (conductor#53). The StateKeeper reads them in its
  own process, through its helper `StateKeeper.StopTable`, so the caller never calls `Repo`
  (guides/architecture/boundary.md, rule 11). A failed read gives `{:error, reason}` and never raises or exits: a busy
  SQLite gives `{:error, :read_failed}`, and a StateKeeper that does not answer gives `{:error, {:exit, reason}}`.
  """
  # shortcut: only the tests read the Stops, dendral/conductor#94 calls it from the API.
  @spec stops_of(binary()) :: {:ok, [StopRecorder.stop()]} | {:error, term()}
  def stops_of(card) do
    case GenServer.call(__MODULE__, {:stops_of, card}) do
      {:ok, stops} -> {:ok, stops}
      :error -> {:error, :read_failed}
    end
  catch
    :exit, reason -> {:error, {:exit, reason}}
  end

  @doc """
  Records `fact`, and publishes a `CardChanged` Event when it changes the walk of its Card. An `Engineers` Fact is
  kept for the Stops, and a `Clock` Fact records the Stops at its time: neither changes a walk.
  """
  @spec update(Facts.fact() | StopRecorder.fact()) :: :ok
  def update(fact), do: GenServer.call(__MODULE__, {:update, fact})

  @impl true
  def init(nil) do
    cards =
      for state <- Repo.all(CardState), into: %{} do
        facts = CardState.facts(state)
        {walk, results} = Lifecycle.walk(state.card, facts, %{})
        {state.card, %{facts: facts, walk: walk, results: results}}
      end

    {:ok, %{cards: cards, stops: StopRecorder.new()}}
  end

  @impl true
  def handle_call({:update, %{card: _card} = fact}, _from, state),
    do: {:reply, :ok, %{state | cards: put_fact(state.cards, fact)}}

  # The time: the StateKeeper replies first, and writes the Stops after the reply (handle_continue/2).
  def handle_call({:update, %{now: _now} = fact}, _from, state),
    do: {:reply, :ok, state, {:continue, {:stops, fact}}}

  # A Fact of no one Card, the Engineers, goes to the Stops only.
  def handle_call({:update, fact}, _from, state),
    do: {:reply, :ok, %{state | stops: StopRecorder.update(state.stops, fact, state.cards)}}

  # The Stops of one Card, the oldest first, for stops_of/1.
  def handle_call({:stops_of, card}, _from, state),
    do: {:reply, StopRecorder.of_card(card), state}

  @impl true
  def handle_continue({:stops, fact}, state),
    do: {:noreply, %{state | stops: StopRecorder.update(state.stops, fact, state.cards)}}

  # Puts `fact` in the Facts of its Card, saves them, and publishes the Event when the walk changes.
  defp put_fact(cards, fact) do
    %{facts: saved, walk: before, results: results} =
      cards[fact.card] || %{facts: %{}, walk: nil, results: %{}}

    facts = Facts.put(saved, fact)
    {walk, results} = Lifecycle.walk(fact.card, facts, results)

    if facts != saved, do: save(fact.card, facts, walk)

    if walk != before or Facts.failed_commits(facts) != Facts.failed_commits(saved),
      do: EventBus.publish(card_changed(fact.card, facts, walk))

    put_in(cards[fact.card], %{facts: facts, walk: walk, results: results})
  end

  defp card_changed(card, facts, walk),
    do:
      struct!(
        CardChanged,
        Map.merge(walk, %{
          card: card,
          column: facts[:column],
          head: head(facts),
          failed_commits: Facts.failed_commits(facts)
        })
      )

  # The newest commit of the Card's pull request, or nil before the Card has one.
  defp head(%{pull_request: %{head: head}}), do: head
  defp head(_facts), do: nil

  # A Card that reaches Done is not open, so its row goes and the table holds the open Cards only.
  # A Card with no row yet is fine (`allow_stale`): it reached Done before its first save.
  defp save(card, _facts, %{stage: :done}),
    do: Repo.delete(%CardState{card: card}, allow_stale: true)

  defp save(card, facts, _walk),
    do:
      Repo.insert!(CardState.new(card, facts),
        on_conflict: {:replace, [:facts, :updated_at]},
        conflict_target: :card
      )
end
