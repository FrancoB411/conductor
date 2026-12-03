defmodule Conductor.Runtime.StateKeeper do
  @moduledoc """
  Records every Fact of each Card and calculates its Stage (guides/architecture/loop-and-state.md, section 4). After
  each Fact, it publishes on the EventBus the Events that `Conductor.Core.Events.of_update/5` gives. When a Fact changes
  the walk of a Card's Transitions, that is one `CardChanged` Event.
  It changes nothing in the OutsideWorld (guides/architecture/boundary.md, rule 6).

  From each `PullRequest` Fact it records the `FailedCommits` of the Card: the commits on which CI failed. When CI fails
  on a new commit, it publishes the Event too, with no change of the walk, so the CommandPicker can pick the FreshStart
  (conductor#33).

  When a Fact changes an input that the Owner approved with the move into Build, it publishes one `InputChanged`
  Event for each new change (`Conductor.Core.Approval`, conductor#84). The Card goes on: the change does not stop it.

  It keeps the saved result of each CheckStep of a Card in memory, with the fingerprint of the Facts the CheckStep
  read, and reuses it while that fingerprint stays the same (conductor#71). A restart runs each CheckStep again.

  It saves the Facts of each open Card in the `card_states` table, and reads them back when it starts, so a restart
  publishes no Event for a Card whose Facts did not change (docs/decisions/0011-facts-in-sqlite.md).

  It also records the Facts of an Account: each grant of the Owner (the `grants` table) and each use of a grant (the
  `grant_uses` table), and ends a grant at the first of its four ends: its count, its time limit, the Owner's withdraw,
  or its Card's Done (guides/architecture/tool-policy.md, section 4; conductor#72). Each call that needs the time
  takes it from the caller, which reads the Clock.
  """

  use GenServer

  alias Conductor.Core.Events
  alias Conductor.Core.Facts
  alias Conductor.Core.Lifecycle
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper.Grants
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo

  @spec start_link(term()) :: GenServer.on_start()
  def start_link(_arg), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc """
  The Board column of `card` that the last `Column` Fact named, or nil when the StateKeeper has none. The Authenticator
  reads it: an Engineer token holds only while its Card is in Build or Review (conductor#97).
  """
  @spec column(binary()) :: binary() | nil
  def column(card), do: GenServer.call(__MODULE__, {:column, card})

  @doc """
  The labels of `card` that the last `Card` Fact named, or `[]`. The tool policy reads them: only the Owner's word
  removes the label Irreversible (conductor#72).
  """
  @spec labels(binary()) :: [binary()]
  def labels(card), do: GenServer.call(__MODULE__, {:labels, card})

  @doc "Records a new grant with `fields` (`Conductor.Runtime.Storage.Grant`), granted at `at`."
  @spec grant(map(), integer()) :: {:ok, Grants.grant()}
  def grant(fields, at), do: GenServer.call(__MODULE__, {:grant, fields, at})

  @doc """
  The live grants of `account` at `at`, and the grants that ended at `at` because their time limit passed. A grant
  that ends this way ends here, at the first read after its time.
  """
  @spec live_grants(binary(), integer()) :: {[Grants.grant()], [Grants.grant()]}
  def live_grants(account, at), do: GenServer.call(__MODULE__, {:live_grants, account, at})

  @doc """
  Records one use of the live grant `id` at `at` for the tool call `call` (`%{tool: name, command: text}`), and counts
  it. The grant after the use: it ended (`ended_why: "count"`) when no use is left.
  """
  @spec use_grant(integer(), %{tool: binary(), command: binary()}, integer()) :: Grants.grant()
  def use_grant(id, call, at), do: GenServer.call(__MODULE__, {:use_grant, id, call, at})

  @doc "Ends every live grant of `account` at `at`, as the Owner's withdraw, and gives the grants that ended."
  @spec withdraw(binary(), integer()) :: [Grants.grant()]
  def withdraw(account, at), do: GenServer.call(__MODULE__, {:withdraw, account, at})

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

  def handle_call({:labels, card}, _from, cards) do
    labels =
      case get_in(cards, [card, :facts, :card]) do
        %{labels: labels} -> labels
        nil -> []
      end

    {:reply, labels, cards}
  end

  def handle_call({:grant, fields, at}, _from, cards),
    do: {:reply, Grants.grant(fields, at), cards}

  def handle_call({:live_grants, account, at}, _from, cards),
    do: {:reply, Grants.live(account, at), cards}

  def handle_call({:use_grant, id, call, at}, _from, cards),
    do: {:reply, Grants.use(id, call, at), cards}

  def handle_call({:withdraw, account, at}, _from, cards),
    do: {:reply, Grants.withdraw(account, at), cards}

  def handle_call({:update, fact}, _from, cards) do
    %{facts: saved, walk: before, results: results} =
      Map.get(cards, fact.card, %{facts: %{}, walk: nil, results: %{}})

    facts = Facts.put(saved, fact)
    {walk, results} = Lifecycle.walk(fact.card, facts, results)

    if facts != saved, do: save(fact.card, facts, walk)

    Enum.each(Events.of_update(fact.card, saved, facts, before, walk), &EventBus.publish/1)

    {:reply, :ok, Map.put(cards, fact.card, %{facts: facts, walk: walk, results: results})}
  end

  # A Card that reaches Done is not open, so its row goes and the table holds the open Cards only.
  # A Card with no row yet is fine (`allow_stale`): it reached Done before its first save.
  # Each grant for the Card ends with it.
  defp save(card, _facts, %{stage: :done}) do
    :ok = Grants.end_card(card)
    Repo.delete(%CardState{card: card}, allow_stale: true)
  end

  defp save(card, facts, _walk),
    do:
      Repo.insert!(CardState.new(card, facts),
        on_conflict: {:replace, [:facts, :updated_at]},
        conflict_target: :card
      )
end
