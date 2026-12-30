defmodule Conductor.Inputs.Sensors.GitHost.DependencyGraph do
  @moduledoc """
  Builds the `Dependencies` Fact from what the DependencyReader read (conductor#797). It reads nothing, so the graph of a
  pass that read only the changed Cards is the graph of a full read.

  - **The roadmap graph (conductor#73, conductor#302):** each open Card of the roadmap milestone with the Cards it waits
    on, the milestone's count, and the roadmap graph file on the roadmap branch. The config names the repo, the
    milestone, the branch and the file (`config :conductor, :roadmap`). A closed blocker goes. An open blocker outside
    the milestone, of this repo or another, is no Card of the graph: the Fact names it with its title, so the graph
    lists it.
  - **The dependency tray (conductor#465):** each open Card on the Board, in the columns Draft, Build and Review and in
    any repo of the organization, with its milestone and the Cards it waits on. A Card in Done is finished, so it is no
    Card of the tray, as for the Board Sensor (conductor#49).
  - **The milestone graphs (conductor#476, conductor#485, conductor#499):** every milestone of the organization, open
    and closed, with its id, its page, its count and its close, and every Card of it, open and closed, with its column
    on the Board (conductor#569) and the Cards it waits on: each Card of the same milestone, open or closed, and each
    open Card outside it, with its title and the title of its milestone. An open milestone names each repo whose
    milestone is still open, with its page (conductor#715).

  **A milestone is one title in the organization (conductor#483):** each repo that holds Cards of a milestone has a
  milestone of the same title in the GitHost, and the module joins them into one milestone, keyed by its title. It is
  open while one of its repo milestones is open. It has the id and the page of its oldest open repo milestone, and its
  close is the newest close of them. The roadmap graph keeps the open Cards of the roadmap milestone of its own repo, as
  the config names it (conductor#73).
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.Dependencies

  @doc """
  The Fact of `read`, what a pass of the DependencyReader read, with the roadmap milestone of `repo` and its graph file.
  """
  @spec fact(Dependencies.read(), String.t(), GitHost.milestone(), GitHost.file()) ::
          Dependencies.t()
  def fact(read, repo, milestone, file) do
    all = named(read)
    titles = by_title(read.milestones)
    members = members(all, titles)
    shown = Map.filter(all, &shown?(&1, repo, milestone.title)) |> Map.new(&with_open_blockers/1)

    shown
    |> Map.filter(&in_roadmap?(&1, repo, milestone.title))
    |> roadmap(milestone, file)
    |> struct!(
      board: with_milestones(blocker_names(shown), shown),
      off_board: outside(shown),
      milestones: milestones(titles, milestone, members),
      members: Map.new(members, fn {title, held} -> {title, graph(held)} end),
      other_blockers: other_blockers(members),
      read: read
    )
  end

  # The roadmap graph holds the open Cards of the roadmap milestone of its own repo only (conductor#73).
  defp roadmap(cards, milestone, file),
    do: %Dependencies{
      cards: blocker_names(cards),
      outside: outside(cards),
      milestone: milestone,
      drawn: file.text,
      commit: file.commit
    }

  defp in_roadmap?({card, entry}, repo, title),
    do: entry.milestone == title and repo_of(card) == repo

  # The tray shows each open Card on the Board and each open Card of the roadmap milestone.
  defp shown?({_card, entry} = held, repo, title),
    do: entry.open and (entry.column != nil or in_roadmap?(held, repo, title))

  defp with_open_blockers({card, entry}),
    do: {card, %{entry | blockers: Enum.filter(entry.blockers, & &1.open)}}

  # The Cards of each milestone of `titles`, by its title.
  defp members(all, titles) do
    held = Enum.group_by(all, fn {_card, entry} -> entry.milestone end)
    Map.new(titles, fn {title, _m} -> {title, Map.new(Map.get(held, title, []))} end)
  end

  # Each Card of `read` with its column, the title of its milestone, and its blockers.
  defp named(read) do
    own = own(read)

    Map.new(read.cards, fn {card, entry} ->
      blockers = newest(entry.blockers || [], own)
      {card, Map.merge(own[card], %{column: read.columns[card], blockers: blockers})}
    end)
  end

  defp own(read) do
    titles = Map.new(read.milestones, &{{&1.repo, &1.id}, &1.title})

    Map.new(read.cards, fn {card, entry} ->
      {card, %{title: entry.title, open: entry.open, milestone: titles[entry.milestone]}}
    end)
  end

  # A blocker of the organization has the title, the state and the milestone that the newest search gave for it.
  defp newest(blockers, own),
    do: for(blocker <- blockers, do: Map.merge(blocker, Map.get(own, blocker.card, %{})))

  # The graph of one milestone, whose Cards are `held`: each Card keeps the Cards it waits on, each Card of the same
  # milestone, open or closed, and each open Card outside it. Its column on the Board is nil for a Card in no column
  # that the reader reads (conductor#569). The Sensor maps the column; `ConductorWeb.MilestoneGraph` decides what it
  # shows.
  defp graph(held),
    do:
      Map.new(held, fn {card, entry} ->
        waits_on =
          for blocker <- entry.blockers,
              Map.has_key?(held, blocker.card) or blocker.open,
              uniq: true,
              do: blocker.card

        {card, %{title: entry.title, open: entry.open, column: entry.column, blockers: waits_on}}
      end)

  # Each open Card outside a milestone of `members` that a Card of it waits on: its title, and the title of its own
  # milestone (nil for none).
  defp other_blockers(members),
    do:
      for(
        {_title, held} <- members,
        {_card, entry} <- held,
        %{open: true} = blocker <- entry.blockers,
        not Map.has_key?(held, blocker.card),
        into: %{},
        do: {blocker.card, %{title: blocker.title, milestone: blocker[:milestone]}}
      )

  defp repo_of(card), do: card |> String.split("#") |> hd()

  # Each milestone of the organization by its title (`by_title/1`), and the roadmap milestone. A milestone counts its
  # Cards over every repo (conductor#483).
  defp milestones(titles, roadmap, members),
    do:
      titles
      |> Map.put_new(roadmap.title, roadmap)
      |> Map.new(fn {title, found} -> {title, counted(found, members[title])} end)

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

  defp counted(milestone, nil), do: milestone

  defp counted(milestone, held) do
    open = Enum.count(held, fn {_card, entry} -> entry.open end)
    %{milestone | open: open, closed: map_size(held) - open}
  end

  # Each Card of the tray keeps the key of its milestone.
  defp with_milestones(cards, shown),
    do:
      Map.new(cards, fn {card, entry} ->
        {card, Map.put(entry, :milestone, shown[card].milestone)}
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
