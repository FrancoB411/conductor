defmodule Conductor.Inputs.Sensors.GitHost.DependencyReader do
  @moduledoc """
  Reads the dependencies of the open Cards for the GitHost Sensor (guides/architecture/loop-and-state.md, section 3),
  through the GitHost Adapter, and gives them as one `Dependencies` Fact. It changes nothing.

  - **The roadmap graph (conductor#73, conductor#302):** each open Card of the roadmap milestone with the Cards it waits
    on, the milestone's count, and the roadmap graph file on the roadmap branch. The config names the repo, the
    milestone, the branch and the file (`config :conductor, :roadmap`). A closed blocker goes. An open blocker outside
    the milestone, of this repo or another, is no Card of the graph: the Fact names it with its title, so the graph
    lists it.
  - **The dependency tray (conductor#465):** each open Card on the Board, in the columns Draft, Build and Review and in
    any repo of the organization, with its milestone and the Cards it waits on, and each milestone that holds one of
    these Cards, with its count. A Card in Done is finished, so it reads no Card there, as the Board Sensor does
    (conductor#49).
  - **The milestone graph of the tray (conductor#476):** every Card, open and closed, of each milestone that holds an
    open Card of the Board, with the Cards it waits on: each Card of the same milestone, open or closed, and each open
    Card outside it, with its title and the title of its milestone.

  **Bound:** on each run it reads one list of Cards of each milestone that holds an open Card of the Board, and one
  dependency list for each open Card of the Board, each open Card of the roadmap milestone and each Card of those
  milestones, each Card only once. It reads one milestone for each milestone that holds an open Card of the Board or of
  the roadmap milestone, the roadmap milestone only once (the Open Question of conductor#73 set the first bound;
  conductor#465 widens it to the Board, and conductor#476 to the whole milestone of each Card of the Board). The other
  lists of Cards are one list of the open Cards of the roadmap milestone and one list of each of the three columns.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.Dependencies

  # The columns of the Board whose open Cards the dependency tray shows (conductor#465).
  @board_columns ["Draft", "Build", "Review"]

  @doc "The `Dependencies` Fact of the roadmap milestone of the config and of the open Cards on the Board."
  @spec read() :: Dependencies.t()
  def read do
    %{repo: repo, milestone: title, branch: branch, path: path} =
      Map.new(Application.fetch_env!(:conductor, :roadmap))

    {:ok, milestone} = GitHost.milestone(repo, title)
    {:ok, file} = GitHost.file(repo, branch, path)
    roadmap = {repo, milestone.title}
    board = board_cards()
    members = members(board)
    blockers = read_blockers(repo, title, roadmap, board, members)

    blockers.listed
    |> fact(roadmap, milestone, file)
    |> struct!(
      members: with_member_blockers(members, blockers.all),
      other_blockers: other_blockers(members, blockers.all)
    )
  end

  # The Fact of `read`, the Cards that it read, with the roadmap milestone and its graph file.
  defp fact(read, roadmap, milestone, file) do
    cards = Map.new(for {card, %{milestone: ^roadmap} = entry} <- read, do: {card, entry})

    %Dependencies{
      cards: blocker_names(cards),
      outside: outside(cards),
      milestone: milestone,
      drawn: file.text,
      commit: file.commit,
      board: read |> blocker_names() |> with_milestones(read),
      milestones: milestones(read, roadmap, milestone),
      off_board: outside(read)
    }
  end

  # One dependency list of each Card, each Card once: `all`, every blocker of each Card read; and `listed`, the open
  # Cards of the roadmap milestone `title` of `repo` and the open Cards on the Board, each with the key of its milestone
  # and its open blockers. A Card of the roadmap milestone that is on the Board too keeps the milestone that the GitHost
  # gives for it.
  defp read_blockers(repo, title, roadmap, board, members) do
    {:ok, open} = GitHost.open_cards(repo, title)

    listed =
      Map.new(open, &{&1.card, %{title: &1.title, milestone: roadmap}})
      |> Map.merge(board)

    all =
      (Map.keys(listed) ++ for({_key, held} <- members, {card, _entry} <- held, do: card))
      |> Enum.uniq()
      |> Map.new(&{&1, blockers_of(&1)})

    %{all: all, listed: Map.new(listed, &with_open_blockers(&1, all))}
  end

  defp blockers_of(card) do
    {:ok, blockers} = GitHost.blockers(card)
    blockers
  end

  defp with_open_blockers({card, entry}, all),
    do: {card, Map.put(entry, :blockers, for(%{open: true} = b <- all[card], do: b))}

  # One list of every Card, open and closed, of each milestone that holds an open Card of the Board, by its key.
  defp members(board) do
    board
    |> Map.values()
    |> Enum.map(& &1.milestone)
    |> Enum.uniq()
    |> Enum.reject(&is_nil/1)
    |> Map.new(fn {repo, title} = key ->
      {:ok, cards} = GitHost.milestone_cards(repo, title)
      {key, Map.new(cards, &{&1.card, %{title: &1.title, open: &1.open}})}
    end)
  end

  # Each Card of a milestone keeps the Cards it waits on: each Card of the same milestone, open or closed, and each
  # open Card outside it.
  defp with_member_blockers(members, all),
    do:
      Map.new(members, fn {key, held} ->
        {key,
         Map.new(held, fn {card, entry} ->
           waits_on =
             for blocker <- all[card],
                 Map.has_key?(held, blocker.card) or blocker.open,
                 uniq: true,
                 do: blocker.card

           {card, Map.put(entry, :blockers, waits_on)}
         end)}
      end)

  # Each open Card outside a milestone of `members` that a Card of it waits on: its title, and the title of its own
  # milestone (nil for none).
  defp other_blockers(members, all),
    do:
      for(
        {_key, held} <- members,
        {card, _entry} <- held,
        %{open: true} = blocker <- all[card],
        not Map.has_key?(held, blocker.card),
        into: %{},
        do: {blocker.card, %{title: blocker.title, milestone: blocker[:milestone]}}
      )

  # The open Cards in the columns of the Board that it reads, each with the key of its milestone.
  defp board_cards do
    Enum.reduce(@board_columns, %{}, fn column, read ->
      {:ok, cards} = GitHost.open_cards_in(column)
      Map.merge(read, Map.new(cards, &{&1.card, %{title: &1.title, milestone: key(&1)}}))
    end)
  end

  # The key of the milestone of a Card: the Card's repo and the milestone's title.
  defp key(%{milestone: nil}), do: nil
  defp key(%{card: card, milestone: title}), do: {card |> String.split("#") |> hd(), title}

  # One read of each milestone that holds a Card of `read`; the roadmap milestone is read already.
  defp milestones(read, roadmap, milestone) do
    read
    |> Map.values()
    |> Enum.map(& &1.milestone)
    |> Enum.uniq()
    |> Enum.reject(&(&1 in [nil, roadmap]))
    |> Map.new(fn {repo, title} = key ->
      {:ok, found} = GitHost.milestone(repo, title)
      {key, found}
    end)
    |> Map.put(roadmap, milestone)
  end

  # Each Card of the tray keeps the key of its milestone.
  defp with_milestones(cards, read),
    do:
      Map.new(cards, fn {card, entry} ->
        {card, Map.put(entry, :milestone, read[card].milestone)}
      end)

  # Each Card keeps its title and the names of its blockers only.
  defp blocker_names(cards),
    do:
      Map.new(cards, fn {card, %{title: title, blockers: blockers}} ->
        {card, %{title: title, blockers: for(blocker <- blockers, do: blocker.card)}}
      end)

  # The title of each open blocker that is no Card of `cards`.
  defp outside(cards),
    do:
      for(
        {_card, %{blockers: blockers}} <- cards,
        %{card: card, title: title} <- blockers,
        not Map.has_key?(cards, card),
        into: %{},
        do: {card, title}
      )
end
