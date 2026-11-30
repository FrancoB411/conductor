defmodule Conductor.Runtime.StateKeeper do
  @moduledoc """
  Records every Fact of each Card and calculates its Stage (guides/architecture/loop-and-state.md, section 4). When a
  Fact changes the walk of a Card's Transitions, the StateKeeper publishes one `CardChanged` Event on the EventBus.
  It changes nothing in the OutsideWorld (guides/architecture/boundary.md, rule 6).

  It saves the Facts of each open Card in the `card_states` table, and reads them back when it starts, so a restart
  publishes no Event for a Card whose Facts did not change (docs/decisions/0010-facts-in-sqlite.md).
  """

  use GenServer

  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo

  @typedoc "A Fact that a Sensor sends."
  @type fact :: Column.t() | PullRequest.t()

  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_arg), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Records `fact`, and publishes a `CardChanged` Event when it changes the walk of its Card."
  @spec update(fact()) :: :ok
  def update(fact), do: GenServer.call(__MODULE__, {:update, fact})

  @doc "The Stage of `card`: `:draft` for a Card with no Facts yet."
  # shortcut: the tests read the Stage here, the API card adds the Card Query that takes a Scope first
  @spec stage(String.t()) :: Lifecycle.stage()
  def stage(card), do: GenServer.call(__MODULE__, {:stage, card})

  @doc "The Facts of `card`, by kind (`:column`, `:pull_request`): an empty map for a Card with no Facts yet."
  # shortcut: the tests read the Facts here, the API card adds the Card Query that takes a Scope first
  @spec facts(String.t()) :: Lifecycle.facts()
  def facts(card), do: GenServer.call(__MODULE__, {:facts, card})

  @impl true
  def init(nil) do
    cards =
      Map.new(Repo.all(CardState), fn state ->
        facts = CardState.facts(state)
        {state.card, %{facts: facts, walk: Lifecycle.walk(state.card, facts)}}
      end)

    {:ok, cards}
  end

  @impl true
  def handle_call({:update, fact}, _from, cards) do
    %{facts: saved, walk: before} = Map.get(cards, fact.card, %{facts: %{}, walk: nil})
    facts = Map.put(saved, kind(fact), fact_value(fact))
    walk = Lifecycle.walk(fact.card, facts)

    if facts != saved, do: save(fact.card, facts, walk)

    if walk != before,
      do:
        EventBus.publish(
          struct!(CardChanged, Map.merge(walk, %{card: fact.card, column: facts[:column]}))
        )

    {:reply, :ok, Map.put(cards, fact.card, %{facts: facts, walk: walk})}
  end

  def handle_call({:stage, card}, _from, cards) do
    stage = if walk = get_in(cards, [card, :walk]), do: walk.stage, else: :draft
    {:reply, stage, cards}
  end

  def handle_call({:facts, card}, _from, cards),
    do: {:reply, get_in(cards, [card, :facts]) || %{}, cards}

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

  defp kind(%Column{}), do: :column
  defp kind(%PullRequest{}), do: :pull_request

  defp fact_value(%Column{column: column}), do: column
  defp fact_value(%PullRequest{} = pull_request), do: pull_request
end
