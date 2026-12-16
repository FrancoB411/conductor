defmodule ConductorWeb.ProgressRows do
  @moduledoc """
  What the Progress page read (`ConductorWeb.Progress`) in the words and numbers of its parts
  (`ConductorWeb.ScreenComponents`, conductor#182; `ConductorWeb.LaneComponents`, conductor#427): each Lane card of
  the stack, the dependency tray of the Card on top (`tray/2`), each row of the two to-do lists, the burn-down and the
  measures (`ConductorWeb.ProgressMeasures`). Each time counts from the time of the last Clock Fact, which the lanes
  give.

  A Card of the milestone's repo reads `#430`; a Card of another repo keeps its repo, such as `platform#758`. Each part
  that names a Card in an element id writes it with no `#`, such as `conductor-430`. The links of a Card and of its pull
  request stay `#`, as on the page of conductor#182: no Fact holds their address yet. The link of the milestone is the
  address that the GitHost Adapter gave in the `Dependencies` Fact.
  """

  alias ConductorWeb.MilestoneGraph
  alias ConductorWeb.ProgressMeasures

  # The newest days of the burn-down that its table shows.
  @shown_days 7

  @doc "The data of the page from `read`, what the Queries gave."
  @spec of(map()) :: map()
  def of(read) do
    titles = read.roadmap.titles
    home = home(read)

    %{
      lanes: for(lane <- read.lanes, do: lane(lane, home)),
      home: home,
      owner: for(item <- read.owner, do: to_do(item, :owner, titles, read.now)),
      tech_lead: for(item <- read.tech_lead, do: to_do(item, :tech_lead, titles, read.now)),
      roadmap: read.roadmap,
      burn_down: burn_down(read.days, read.roadmap.milestone),
      measures: ProgressMeasures.of(read.weeks)
    }
  end

  # A Lane card of the stack (`ConductorWeb.LaneComponents.lane_stack/1`). Its title comes from `Queries.Lanes`
  # (`StateKeeper.ProgressView`), or is the Card when no Fact names it. Its now line is the newest line of its Card's
  # Action log, or the words of its state when the log is empty, with its time in that state.
  defp lane(lane, home),
    do: %{
      id: dom(lane.card),
      card: lane.card,
      number: short(lane.card, home),
      title: lane.title || lane.card,
      pill: lane.pill,
      time: clock(lane.total),
      eta: lane.eta,
      timing: if(lane.delayed?, do: :delayed, else: :on_time),
      now: lane.line || sentence(lane.words),
      since: clock(lane.seconds),
      description: lane.summary || "",
      href: "#",
      pr: lane.pr && "PR #{lane.pr}",
      pr_href: "#"
    }

  @doc """
  The assigns of the dependency tray (`ConductorWeb.LaneComponents.dependency_tray/1`) of `top`, the Card of the Lane
  card on top, from `data` (`of/1`): the picked Card's own milestone with its name, its link and its count (nil for a
  Card in no milestone), the Card with the Cards it waits on and the Cards that wait on it, in any repo of the
  organization (`Conductor.Core.Roadmap.neighbours/2`, through the StateKeeper), and the Draft chips of its milestone
  (conductor#465). A Card of another milestone shows the name of its milestone. When the tray holds Cards of two or more
  repos, each Card shows its repo. Nil with no Lane on top or before the first `Dependencies` Fact.

  Its `graph` is the whole milestone of the picked Card (conductor#476): every Card of the milestone, open and closed,
  and each open Card outside it that one of them waits on, by its id; an edge `{waited_on, waiter}` for each
  dependency; and an edge `{card, :milestone}` from each Card of the milestone that no Card of the milestone waits on,
  so every chain ends in one final node, the milestone, never a Card (docs/decisions/20261212224205-the-milestone-is-the-
  epic.md). Nil for a Card in no milestone.
  """
  @spec tray(map(), String.t() | nil) :: map() | nil
  def tray(_data, nil), do: nil
  def tray(%{roadmap: %{milestone: nil}}, _top), do: nil

  def tray(%{roadmap: roadmap, lanes: lanes, home: home}, top) do
    case Enum.find(lanes, &(&1.card == top)) do
      nil -> nil
      lane -> roadmap |> tray(lanes, home, lane) |> with_graph(roadmap, lanes, home, lane)
    end
  end

  defp tray(roadmap, lanes, home, lane) do
    running = Map.new(lanes, &{&1.card, &1.pill})

    %{waits_on: waits_on, waited_by: waited_by, milestone: own} =
      roadmap.cards[lane.card] || %{waits_on: [], waited_by: [], milestone: nil}

    home = tray_home([lane.card | waits_on ++ waited_by], home)

    %{
      milestone: milestone(roadmap, lanes, own),
      picked: %{id: lane.card, number: short(lane.card, home), title: lane.title, pill: lane.pill},
      cards: Map.new(waits_on ++ waited_by, &{&1, graph_card(&1, roadmap, running, home, own)}),
      edges: edges(lane.card, waits_on, waited_by),
      drafts: drafts(roadmap, running, home, own)
    }
  end

  # The home repo of a tray: none when its Cards are of two or more repos, so each Card shows its repo.
  defp tray_home(cards, home) do
    case cards |> Enum.map(&elem(key(&1), 0)) |> Enum.uniq() do
      [_one] -> home
      _many -> nil
    end
  end

  # The milestone graph of the tray (conductor#476, `ConductorWeb.MilestoneGraph`): nil for a Card in no milestone, or
  # before the Sensor read its milestone's Cards. When the graph holds Cards of two or more repos, each Card shows its
  # repo.
  defp with_graph(tray, roadmap, lanes, home, lane) do
    running = Map.new(lanes, &{&1.card, &1.pill})
    Map.put(tray, :graph, graph(roadmap, lane, running, home, tray.milestone))
  end

  defp graph(roadmap, lane, running, home, milestone) do
    own = milestone_of(roadmap, lane.card)

    case own && Map.get(roadmap[:graphs] || %{}, own) do
      nil ->
        nil

      held ->
        home = tray_home([lane.card | MilestoneGraph.cards(held)], home)

        MilestoneGraph.of(held, %{
          picked: lane.card,
          milestone: milestone,
          running: running,
          number: &short(&1, home),
          draft: roadmap.draft,
          done: roadmap.done,
          other_blockers: roadmap[:other_blockers] || %{}
        })
    end
  end

  defp edges(card, waits_on, waited_by),
    do: for(on <- waits_on, do: {on, card}) ++ for(waiter <- waited_by, do: {card, waiter})

  # The milestone of the tray: its name, the link of its page, its count, and how many of its Cards run. Nil for a
  # Card in no milestone.
  defp milestone(_roadmap, _lanes, nil), do: nil

  # The GitHost Sensor reads each milestone that holds a Card of the tray, so `milestones` holds `own`.
  defp milestone(roadmap, lanes, own) do
    milestone = Map.fetch!(roadmap.milestones, own)

    %{
      name: milestone.title,
      href: milestone[:url] || "#",
      closed: milestone.closed,
      total: milestone.open + milestone.closed,
      running: Enum.count(lanes, &(milestone_of(roadmap, &1.card) == own))
    }
  end

  defp milestone_of(roadmap, card), do: get_in(roadmap.cards, [card, :milestone])

  # The Draft chips: the open Cards of the picked Card's milestone that no Engineer works on, ready or waiting on an
  # open Card. None for a Card in no milestone.
  defp drafts(_roadmap, _running, _home, nil), do: %{ready: [], waiting: []}

  defp drafts(roadmap, running, home, own) do
    {ready, waiting} =
      for({card, %{milestone: ^own}} <- roadmap.cards, not Map.has_key?(running, card), do: card)
      |> Enum.sort_by(&key/1)
      |> Enum.split_with(&(roadmap.cards[&1].waits_on == []))

    %{
      ready: Enum.map(ready, &chip(&1, roadmap, home)),
      waiting: Enum.map(waiting, &chip(&1, roadmap, home))
    }
  end

  # A Graph card of the tray: a Card that an Engineer works on shows the pill of its Lane; any other open Card is a
  # Draft, ready or waiting on the open Cards it names. A Card off the Board names no reason: the Sensor did not read
  # what it waits on. A Card of another milestone than `own`, the picked Card's, names its milestone.
  defp graph_card(card, roadmap, running, home, own) do
    entry = roadmap.cards[card]

    %{
      id: card,
      number: short(card, home),
      title: roadmap.names[card] || card,
      pill: running[card] || roadmap.draft,
      why: if(running[card] || entry == nil, do: nil, else: why(entry.waits_on, home)),
      other: other(entry, own)
    }
  end

  defp other(%{milestone: {_repo, title} = milestone}, own) when milestone != own, do: title
  defp other(_entry, _own), do: nil

  defp why([], _home), do: "Ready: nothing in its way"
  defp why(cards, home), do: "Waits on " <> Enum.map_join(cards, ", ", &short(&1, home))

  defp chip(card, roadmap, home),
    do: %{id: card, number: short(card, home), title: roadmap.names[card] || card}

  # The repo whose Cards read with no repo: the repo of the milestone's Cards, or of the first Lane.
  defp home(%{roadmap: %{titles: titles}, lanes: lanes}) do
    case Enum.map(Map.keys(titles), &key/1) ++ Enum.map(lanes, &key(&1.card)) do
      [] -> nil
      keys -> keys |> Enum.min() |> elem(0)
    end
  end

  # `conductor#430` reads `#430` when `conductor` is the home repo, and `Dendral-Platform#758` reads
  # `Dendral-Platform#758` when it is not.
  defp short(card, home) do
    case String.split(card, "#", parts: 2) do
      [^home, number] -> "#" <> number
      _other -> card
    end
  end

  @doc "A Card as an element id names it: `conductor#430` gives `conductor-430`."
  @spec dom(String.t()) :: String.t()
  def dom(card), do: card |> String.downcase() |> String.replace(~r/[^a-z0-9]+/, "-")

  defp key(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, String.to_integer(number)}
  end

  # A time on a Lane card, as the approved design writes it: "12m", or "1h 21m" from one hour on; "–" when Conductor
  # cannot tell.
  defp clock(nil), do: "–"
  defp clock(seconds) when seconds < 3600, do: "#{div(seconds, 60)}m"
  defp clock(seconds), do: "#{div(seconds, 3600)}h #{rem(div(seconds, 60), 60)}m"

  # One row of a to-do list. A Delay is red, a Wait amber. An item names its Card in its id, the repo too, since two
  # repos can each hold a Card of the same number: `conductor#182` gives `owner-to-do-conductor-182`. An item of no
  # Card, of a failed Deploy, of an unreachable Sensor or of either that the TechLead did not see in time
  # (`Conductor.Core.ToDo`), names its Cause in its id.
  defp to_do(%{card: nil} = item, role, _titles, _now),
    do: %{
      dom_id: "#{list_id(role)}-#{item.cause}",
      card: nil,
      title: item.waits_on,
      reason: no_card_reason(item),
      time: "",
      state: if(role == :owner, do: :error, else: :warning)
    }

  defp to_do(item, role, titles, now),
    do: %{
      dom_id: "#{list_id(role)}-#{String.replace(item.card, "#", "-")}",
      card: number(item.card),
      title: titles[item.card] || item.card,
      reason: reason(item, role),
      time: since(item.since, now),
      state: if(role == :owner, do: :error, else: :warning)
    }

  defp list_id(:owner), do: "owner-to-do"
  defp list_id(:tech_lead), do: "tech-lead-to-do"

  defp reason(%{waits_on: words, time_left: left}, :tech_lead) when is_integer(left),
    do: "#{sentence(words)}, #{duration(max(left, 0))} left of its budget"

  defp reason(%{waits_on: words}, _role), do: sentence(words)

  defp no_card_reason(%{step: step, commit: commit}),
    do: "Deploy of #{String.slice(commit, 0, 7)} failed at #{step}"

  defp no_card_reason(%{failures: failures}), do: "#{failures} reads in a row failed"

  # An item that the TechLead did not see in time (`Conductor.Core.ToDo.not_acknowledged/2`) keeps no commit and no
  # failures: its text names what waits (conductor#358).
  defp no_card_reason(%{text: text}) when is_binary(text), do: text

  defp since(%DateTime{} = since, %DateTime{} = now),
    do: duration(max(DateTime.diff(now, since), 0))

  defp since(_since, _now), do: ""

  # The burn-down: the newest count, its change over the saved days, the line of the open Cards by day, and the
  # newest rows, the newest first. Nil before the first count.
  defp burn_down([], _milestone), do: nil

  defp burn_down(days, milestone) do
    newest = List.last(days)

    %{
      title: (milestone && milestone.title) || "",
      open: newest.open,
      total: newest.total,
      change: change(days),
      values: Enum.map(days, & &1.open),
      first: hd(days).day,
      rows: days |> Enum.reverse() |> Enum.take(@shown_days)
    }
  end

  defp change([_one]), do: "first count today"

  defp change(days) do
    diff = List.last(days).open - hd(days).open
    sign = if diff > 0, do: "+", else: if(diff < 0, do: "−", else: "±")
    "#{sign}#{abs(diff)} open in #{length(days)} days"
  end

  # A time in a state, as the to-do lists show it: "12 min", or "2 h 10 min" from one hour on; "–" when Conductor cannot
  # tell.
  defp duration(seconds) when seconds < 3600, do: "#{div(seconds, 60)} min"
  defp duration(seconds), do: "#{div(seconds, 3600)} h #{rem(div(seconds, 60), 60)} min"

  # "waiting on CI" gives "Waiting on CI".
  defp sentence(words) do
    {first, rest} = String.split_at(words, 1)
    String.upcase(first) <> rest
  end

  # The number of a Card, as a to-do row names it: `conductor#182` gives `182`.
  defp number(card), do: card |> String.split("#") |> List.last()
end
