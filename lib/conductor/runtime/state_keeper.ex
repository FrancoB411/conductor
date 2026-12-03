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
  """

  use GenServer

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts
  alias Conductor.Core.Lifecycle
  alias Conductor.Runtime.EventBus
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
  The Board column of `card` that the last `Column` Fact named, or nil when the StateKeeper has none. The Authenticator
  reads it: an Engineer token holds only while its Card is in Build or Review (conductor#97).
  """
  @spec column(binary()) :: binary() | nil
  def column(card), do: GenServer.call(__MODULE__, {:column, card})

  @doc "Records `fact`, and publishes a `CardChanged` Event when it changes the walk of its Card."
  @spec update(Facts.fact()) :: :ok
  def update(fact), do: GenServer.call(__MODULE__, {:update, fact})

  @impl true
  def init(nil) do
    cards =
      Map.new(Repo.all(CardState), fn state ->
        facts = CardState.facts(state)
        {walk, results} = Lifecycle.walk(state.card, facts, %{})
        {state.card, %{facts: facts, walk: walk, results: results}}
      end)

    {:ok, cards}
  end

  @impl true
  def handle_call({:column, card}, _from, cards),
    do: {:reply, get_in(cards, [card, :facts, :column]), cards}

  def handle_call({:update, fact}, _from, cards) do
    %{facts: saved, walk: before, results: results} =
      Map.get(cards, fact.card, %{facts: %{}, walk: nil, results: %{}})

    facts = Facts.put(saved, fact)
    {walk, results} = Lifecycle.walk(fact.card, facts, results)

    if facts != saved, do: save(fact.card, facts, walk)

    if walk != before or Facts.failed_commits(facts) != Facts.failed_commits(saved),
      do: EventBus.publish(card_changed(fact.card, facts, walk))

    {:reply, :ok, Map.put(cards, fact.card, %{facts: facts, walk: walk, results: results})}
  end

  defp card_changed(card, facts, walk),
    do:
      struct!(
        CardChanged,
        Map.merge(walk, %{
          card: card,
          column: facts[:column],
          head: get_in(facts, [:pull_request, Access.key(:head)]),
          failed_commits: Facts.failed_commits(facts)
        })
      )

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
