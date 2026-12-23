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
    Card outside it, with its title and the title of its milestone. Each Card keeps its column on the Board: Draft,
    Build, Review, or nil (conductor#569).
  - **The Milestones panel (conductor#485):** every open milestone of the organization, with its id, its page and its
    count, and the graph of each, as for a milestone of the Board. One title in two repos is one milestone, with the
    id and the page of its oldest open repo milestone. It names each repo whose milestone is still open, with its page
    (conductor#715).
  - **The Shipped panel (conductor#499):** every closed milestone of the organization, with its close and its graph. A
    title is closed when each of its repo milestones is closed, and its close is the newest of theirs. The reader
    reads the Cards of a closed milestone once: when the roadmap that the StateKeeper keeps holds its graph with the
    same close, the Fact keeps that graph and the reader reads no Card of it. A Card of the Board in that milestone
    makes the reader read it again.

  **A milestone is one title in the organization (conductor#483):** each repo that holds Cards of a milestone has a
  milestone of the same title in the GitHost, and the reader joins them into one milestone, keyed by its title. One
  search of the organization gives the Cards of every repo, and the milestone counts them all. The roadmap graph keeps
  the open Cards of the roadmap milestone of its own repo, as the config names it (conductor#73).

  **Bound:** on each run it reads one list of the repos of the organization. It reads one list of the milestones of
  each of those repos in every state, one page for each 50 milestones. Over every repo of the organization, it reads
  one list of Cards for each open milestone title and for each title that holds an open Card of the Board. It also
  reads one list of Cards for each closed title that the kept roadmap does not hold with the same close. It reads one
  dependency list for each open Card of the Board and each open Card of the roadmap milestone. It also reads one
  dependency list for each Card of those milestones, each Card only once. So a closed milestone costs the reads of its
  Cards once after each restart and each new close (conductor#499). It reads one repo's milestone for each milestone
  title that holds an open Card of the Board or of the roadmap milestone, the roadmap milestone only once (the Open
  Question of conductor#73 set the first bound; conductor#465 widens it to the Board, conductor#476 to the whole
  milestone of each Card of the Board, conductor#483 to every repo of that milestone's title, conductor#485 to every
  open milestone, and conductor#499 to each closed milestone once). The other lists of Cards are one list of the open
  Cards of the roadmap milestone and one list of each of the three columns.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Facts.Dependencies

  # The columns of the Board whose open Cards the dependency tray shows (conductor#465), from the one column list of the
  # CommandPicker (conductor#587).
  @board_columns CommandPicker.columns(:draft, :review)

  @doc """
  The `Dependencies` Fact of the roadmap milestone of the config and of the open Cards on the Board. `kept` is the
  roadmap that the StateKeeper keeps of the last Fact (`StateKeeper.roadmap/0`): its `milestones`, `graphs` and
  `other_blockers` give the graph of each closed milestone that the reader read already (conductor#499). An empty map
  reads every milestone.
  """
  @spec read(map()) :: Dependencies.t()
  def read(kept) do
    %{repo: repo, milestone: title, branch: branch, path: path} =
      Map.new(Application.fetch_env!(:conductor, :roadmap))

    {:ok, milestone} = GitHost.milestone(repo, title)
    {:ok, file} = GitHost.file(repo, branch, path)
    roadmap = milestone.title
    board = board_cards()
    {:ok, listed} = GitHost.milestones()
    titles = by_title(listed)
    shipped = shipped(titles, board, kept)
    members = members(board, titles, shipped)
    blockers = read_blockers(repo, title, roadmap, board, members)

    blockers.listed
    |> fact(repo, milestone, file, {Map.merge(members, shipped), titles})
    |> struct!(graphs(members, blockers.all, {shipped, kept}))
  end

  # The milestone graphs of the Fact: those that the reader read, and those of `shipped` as `kept` holds them.
  defp graphs(members, all, {shipped, kept}),
    do: [
      members: members |> with_member_blockers(all) |> Map.merge(shipped),
      other_blockers: Map.merge(kept_blockers(shipped, kept), other_blockers(members, all))
    ]

  # The graph that `kept` holds of each closed milestone of `titles` with the same close, by its title: the reader
  # reads none of its Cards again (conductor#499). A milestone that holds an open Card of the Board is read again.
  defp shipped(titles, board, kept) do
    graphs = Map.get(kept, :graphs, %{})
    was = Map.get(kept, :milestones, %{})
    on_board = MapSet.new(Map.values(board), & &1.milestone)

    for {title, %{state: "closed", closed_at: at}} <- titles,
        match?(%{state: "closed", closed_at: ^at}, was[title]),
        Map.has_key?(graphs, title),
        not MapSet.member?(on_board, title),
        into: %{},
        do: {title, graphs[title]}
  end

  # Each open Card outside a kept graph of `shipped` that a Card of it waits on, as `kept` holds it.
  defp kept_blockers(shipped, kept) do
    held = Map.get(kept, :other_blockers, %{})

    for {_title, graph} <- shipped,
        {_card, %{blockers: on}} <- graph,
        blocker <- on,
        not Map.has_key?(graph, blocker),
        Map.has_key?(held, blocker),
        into: %{},
        do: {blocker, held[blocker]}
  end

  # The Fact of `read`, the Cards that it read, with the roadmap milestone of `repo` and its graph file. The roadmap
  # graph holds the Cards of the roadmap milestone of `repo` only (conductor#73).
  defp fact(read, repo, milestone, file, {members, titles}) do
    roadmap = milestone.title

    cards =
      Map.new(
        for {card, %{milestone: ^roadmap} = entry} <- read,
            repo_of(card) == repo,
            do: {card, entry}
      )

    %Dependencies{
      cards: blocker_names(cards),
      outside: outside(cards),
      milestone: milestone,
      drawn: file.text,
      commit: file.commit,
      board: read |> blocker_names() |> with_milestones(read),
      milestones: milestones(read, milestone, members, titles),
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

  # One list of every Card, open and closed, of each milestone that holds an open Card of the Board and of each
  # milestone of the organization, open or closed, in every repo of the organization, by its title; but none of a
  # milestone of `shipped`, whose graph the StateKeeper keeps (conductor#499).
  defp members(board, titles, shipped) do
    board
    |> Map.values()
    |> Enum.map(& &1.milestone)
    |> Kernel.++(Map.keys(titles))
    |> Enum.uniq()
    |> Enum.reject(&(is_nil(&1) or Map.has_key?(shipped, &1)))
    |> Map.new(fn title ->
      {:ok, cards} = GitHost.milestone_cards(title)
      {title, Map.new(cards, &{&1.card, member(&1, board)})}
    end)
  end

  # A Card of a milestone: its title, whether it is open, and its column on the Board, nil for a Card in no column that
  # the reader reads (conductor#569). The Sensor maps the column; `ConductorWeb.MilestoneGraph` decides what it shows.
  defp member(card, board),
    do: %{title: card.title, open: card.open, column: get_in(board, [card.card, :column])}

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

  # The open Cards in the columns of the Board that it reads, each with the key of its milestone and its column.
  defp board_cards do
    Enum.reduce(@board_columns, %{}, fn column, read ->
      {:ok, cards} = GitHost.open_cards_in(column)

      Map.merge(
        read,
        Map.new(cards, &{&1.card, %{title: &1.title, milestone: key(&1), column: column}})
      )
    end)
  end

  # The key of the milestone of a Card: the milestone's title.
  defp key(%{milestone: title}), do: title

  defp repo_of(card), do: card |> String.split("#") |> hd()

  # Each milestone of the organization and each milestone that holds a Card of `read`, by its title (`by_title/1`).
  # Any other milestone is one read of the milestone of the first repo, by name, of the Cards of `read` that it holds;
  # the roadmap milestone is read already. A milestone whose Cards `members` holds counts them over every repo
  # (conductor#483).
  defp milestones(read, roadmap, members, titles) do
    read
    |> repos_by_milestone(roadmap.title)
    |> Map.drop(Map.keys(titles))
    |> Map.new(fn {title, repos} -> {title, read_milestone(Enum.min(repos), title)} end)
    |> Map.put_new(roadmap.title, roadmap)
    |> Map.merge(titles)
    |> Map.new(fn {title, found} -> {title, counted(found, members[title])} end)
  end

  # Each milestone of the organization by its title (conductor#483). A title is open while one of its repo milestones
  # is open, and is then its oldest open repo milestone, the one of the lowest id (conductor#485). A title is closed
  # when each of its repo milestones is closed: it is its oldest repo milestone, closed at the newest close of them
  # (conductor#499).
  defp by_title(listed),
    do:
      listed
      |> Enum.group_by(& &1.title)
      |> Map.new(fn {title, found} -> {title, joined(found)} end)

  # One milestone of the repo milestones `found` of one title.
  defp joined(found) do
    case Enum.filter(found, &(&1.state == "open")) do
      [] ->
        closed_at =
          found |> Enum.flat_map(&time(&1.closed_at)) |> Enum.max(DateTime, fn -> nil end)

        found |> Enum.min_by(& &1.id) |> as_milestone("closed", closed_at, [])

      open ->
        open |> Enum.min_by(& &1.id) |> as_milestone("open", nil, open_in(open))
    end
  end

  # The repo and the page of each open repo milestone of `open`, by the name of the repo (conductor#715).
  defp open_in(open),
    do: open |> Enum.map(&Map.take(&1, [:repo, :url])) |> Enum.sort_by(& &1.repo)

  # The time of the close of a milestone, from the ISO 8601 text that the GitHost gives: a list of one time, or an empty
  # list when the GitHost gives no time or a text that is no time. An unknown close does not stop the read
  # (conductor#499).
  defp time(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, time, _offset} -> [time]
      {:error, _reason} -> []
    end
  end

  defp time(_none), do: []

  defp as_milestone(found, state, closed_at, open_in),
    do: %{
      id: found.id,
      title: found.title,
      description: "",
      state: state,
      url: found.url,
      open: found.open,
      closed: found.closed,
      closed_at: closed_at,
      open_in: open_in
    }

  # The repos of the Cards of `read` of each milestone, by its title, but for the milestone titled `skip`.
  defp repos_by_milestone(read, skip),
    do:
      for(
        {card, %{milestone: title}} <- read,
        title not in [nil, skip],
        reduce: %{},
        do: (held -> Map.update(held, title, [repo_of(card)], &[repo_of(card) | &1]))
      )

  defp read_milestone(repo, title) do
    {:ok, found} = GitHost.milestone(repo, title)
    found
  end

  defp counted(milestone, nil), do: milestone

  defp counted(milestone, held) do
    open = Enum.count(held, fn {_card, entry} -> entry.open end)
    %{milestone | open: open, closed: map_size(held) - open}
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
