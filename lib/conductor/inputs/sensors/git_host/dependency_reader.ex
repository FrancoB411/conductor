defmodule Conductor.Inputs.Sensors.GitHost.DependencyReader do
  @moduledoc """
  Reads the dependencies of the Cards for the GitHost Sensor (guides/architecture/loop-and-state.md, section 3),
  through the GitHost Adapter, and gives them as one `Dependencies` Fact. It changes nothing.
  `DependencyGraph` builds the Fact from what the pass read.

  **One pass (conductor#797):** the reader starts from `kept`, what the last pass read, and asks the GitHost which Cards
  changed since. It reads the dependency list of those Cards only, and builds the whole Fact from `kept` again. A blocker
  that changed gives its new title, state and milestone from the search itself.

  - The question starts at the newest `updated_at` that the GitHost gave, less 5 seconds, never at the clock of the
    workstation. A Card with the `updated_at` that `kept` holds did not change.
  - The time of the GitHost has whole seconds. When a Card changed in the same second as the search, a later change can
    have the same `updated_at`. So the next pass reads that Card once more.
  - A failed read raises, and the StateKeeper keeps the `kept` of the pass before. So the next pass asks from the same
    time.
  - **The full read**, at each start and once an hour, asks for every Card. It covers what `updated_at` does not show: a
    deleted Card, an edit of a milestone itself, and a blocker of another organization.

  **Bound:** a pass in which no Card changed sends 3 requests: the search, the roadmap milestone and the roadmap graph
  file. A pass with changed Cards adds one dependency list for each of them that is on the Board or in a milestone, one
  list of each of the three columns, one list of the repos of the organization, and one list of the milestones of each
  repo. The full read sends one page of the search for each 50 Cards of the organization, those lists, and one
  dependency list for each Card on the Board or in an open milestone. It reads the dependencies of a Card of a closed
  milestone once after each start and each change of the Card (conductor#499). In memory, `kept` is one entry for each
  Card of the organization, open and closed: its title and its blockers, and no text. Each pass replaces it.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Inputs.Sensors.GitHost.DependencyGraph

  # The columns of the Board whose open Cards the dependency tray shows (conductor#465), from the one column list of the
  # CommandPicker (conductor#587).
  @board_columns CommandPicker.columns(:draft, :review)

  # How many seconds before the newest `updated_at` the search starts: a write that ends late in the GitHost shows.
  @overlap 5

  # The seconds between two full reads.
  @full_every 3600

  @doc """
  The `Dependencies` Fact of the roadmap milestone of the config and of the Cards of the organization. `kept` is what
  the last pass read, the `read` of its Fact (`StateKeeper.dependencies_read/0`), or nil for a full read.
  """
  @spec read(Dependencies.read() | nil) :: Dependencies.t()
  def read(kept) do
    %{repo: repo, milestone: title, branch: branch, path: path} =
      Map.new(Application.fetch_env!(:conductor, :roadmap))

    {:ok, milestone} = GitHost.milestone(repo, title)
    {:ok, file} = GitHost.file(repo, branch, path)
    kept |> pass() |> DependencyGraph.fact(repo, milestone, file)
  end

  defp pass(nil), do: full(%{})

  defp pass(kept) do
    {:ok, found} = GitHost.changed_cards(DateTime.add(kept.since, -@overlap))

    if DateTime.diff(found.at, kept.full_at) >= @full_every,
      do: full(kept.cards),
      else: changed(kept, found)
  end

  # Every Card of the organization, with `was`, the Cards of the last pass. A Card that a person deleted is in no
  # answer, so it goes. A Card of a closed milestone that did not change keeps its blockers (conductor#499).
  defp full(was) do
    {:ok, found} = GitHost.changed_cards(nil)
    lists = lists()

    finished = finished(found.cards, lists)

    found
    |> entries(Map.filter(was, fn {card, _entry} -> card in finished end))
    |> with_blockers(lists)
    |> Map.merge(%{since: since(found), full_at: found.at})
  end

  # Each Card of `found`, with the blockers that `kept` holds of it when it did not change.
  defp entries(found, kept) do
    names = MapSet.new(found.cards, & &1.card)

    Map.new(found.cards, fn card ->
      old = kept[card.card]
      blockers = if same?(card, old), do: existing(old.blockers, names)
      {card.card, %{entry(card, found.at) | blockers: blockers}}
    end)
  end

  # The names of the Cards of the closed milestones of `lists` that are in no column of the Board.
  defp finished(cards, lists) do
    closed = for %{state: "closed"} = m <- lists.milestones, do: {m.repo, m.id}

    for %{card: card, milestone: id} <- cards,
        {repo_of(card), id} in closed,
        not Map.has_key?(lists.columns, card),
        into: MapSet.new(),
        do: card
  end

  # The blockers that are still a Card of the organization, or a Card of another one.
  defp existing(blockers, names),
    do: Enum.filter(blockers, &(MapSet.member?(names, &1.card) or String.contains?(&1.card, "/")))

  # `kept` with the Cards that changed since.
  defp changed(kept, found) do
    case Enum.reject(found.cards, &same?(&1, kept.cards[&1.card])) do
      [] ->
        %{kept | since: since(found)}

      changed ->
        kept.cards
        |> Map.merge(Map.new(changed, &{&1.card, entry(&1, found.at)}))
        |> with_blockers(lists())
        |> Map.merge(%{since: since(found), full_at: kept.full_at})
    end
  end

  # Whether the kept Card `was` holds `card` as the GitHost gives it, with no later change in the same second.
  defp same?(_card, nil), do: false
  defp same?(card, was), do: was.settled? and was.updated_at == card.updated_at

  # A Card that changed, with its blockers not read yet (nil). It is settled when the search ran in a later second than
  # its change.
  defp entry(card, at),
    do: %{
      title: card.title,
      open: card.open,
      milestone: card.milestone && {repo_of(card.card), card.milestone},
      updated_at: card.updated_at,
      settled?: DateTime.after?(at, card.updated_at),
      blockers: nil
    }

  # The newest `updated_at` of the answer, for the next search. A Card on a later page can have a change that is newer
  # than the first page, so the search never starts after the time of the first page.
  defp since(%{cards: cards, at: at}),
    do:
      cards
      |> Enum.map(& &1.updated_at)
      |> Enum.max(DateTime, fn -> at end)
      |> then(&Enum.min([&1, at], DateTime))

  # The column of each open Card in the columns of the Board that the tray shows, and each milestone of each repo.
  defp lists do
    columns =
      for column <- @board_columns,
          {:ok, cards} = GitHost.open_cards_in(column),
          %{card: card} <- cards,
          into: %{},
          do: {card, column}

    {:ok, milestones} = GitHost.milestones()
    %{columns: columns, milestones: milestones}
  end

  # `cards` with `lists`, and one dependency list of each Card on the Board or in a milestone whose blockers are not
  # read yet.
  defp with_blockers(cards, lists) do
    cards =
      Map.new(cards, fn {card, entry} ->
        drawn? = entry.milestone != nil or Map.has_key?(lists.columns, card)
        {card, if(entry.blockers == nil and drawn?, do: read_blockers(card, entry), else: entry)}
      end)

    Map.put(lists, :cards, cards)
  end

  defp read_blockers(card, entry) do
    {:ok, blockers} = GitHost.blockers(card)
    %{entry | blockers: blockers}
  end

  defp repo_of(card), do: card |> String.split("#") |> hd()
end
