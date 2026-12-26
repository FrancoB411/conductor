defmodule ConductorWeb.ProgressRows do
  @moduledoc """
  What the Progress page read (`ConductorWeb.Progress`) in the words and numbers of its parts
  (`ConductorWeb.ScreenComponents`, conductor#182; `ConductorWeb.LaneComponents`, conductor#427). It gives these items:

    * each Lane card of the stack, and the dependency tray of the Card on top (`tray/2`);
    * each open milestone of the Milestones panel in priority order, with its graph (conductor#485), and each repo that
      holds it open when all its Cards are done (conductor#715);
    * each closed milestone of the Shipped panel, newest close first, with its close date and its graph (conductor#499);
    * each row of the two to-do lists;
    * the tile "Cards done per day" (`ConductorWeb.CardsPerDay`, conductor#733);
    * the measures and the count of the Cards merged today (`ConductorWeb.ProgressMeasures`, conductor#582),
      with the charts of the section Capacity (conductor#732).

  Each time counts from the time of the last Clock Fact, which the lanes give.

  A Card of the milestone's repo reads `#430`; a Card of another repo keeps its repo, such as `platform#758`. Each part
  that names a Card in an element id writes it with no `#`, such as `conductor-430`. The links of a Card and of its pull
  request stay `#`, as on the page of conductor#182: no Fact holds their address yet. The link of the milestone is the
  address that the GitHost Adapter gave in the `Dependencies` Fact.
  """

  alias ConductorWeb.CardsPerDay
  alias ConductorWeb.MilestoneGraph
  alias ConductorWeb.ProgressMeasures

  @doc "The data of the page from `read`, what the Queries gave."
  @spec of(map()) :: map()
  def of(read) do
    titles = read.roadmap.titles
    home = home(read)
    {milestones, context} = milestones(read.roadmap, read.lanes, home)
    merged_today = ProgressMeasures.merged_today(read.today)

    %{
      lanes: for(lane <- read.lanes, do: lane(lane, home)),
      milestones: milestones,
      shipped: shipped(read.roadmap, read.lanes, context),
      home: home,
      owner: for(item <- read.owner, do: to_do(item, :owner, titles, read.now)),
      tech_lead: for(item <- read.tech_lead, do: to_do(item, :tech_lead, titles, read.now)),
      roadmap: read.roadmap,
      measures: ProgressMeasures.of(read.today, read.capacity),
      merged_today: merged_today,
      cards_per_day: CardsPerDay.of(read.days, merged_today)
    }
  end

  # A Lane card of the stack (`ConductorWeb.LaneComponents.lane_stack/1`). Its title comes from `Queries.Lanes`
  # (`StateKeeper.ProgressView`), or is the Card when no Fact names it. It shows only its Card (conductor#485): no now
  # line and no description.
  defp lane(lane, home),
    do: %{
      id: dom(lane.card),
      card: lane.card,
      number: short(lane.card, home),
      title: lane.title || lane.card,
      pill: lane.pill,
      acting: lane[:acting] != nil,
      on_deck: lane[:cause] == "engineer-waiting",
      time: clock(lane.total),
      eta: lane.eta,
      timing: if(lane.delayed?, do: :delayed, else: :on_time),
      href: "#",
      pr: lane.pr && "PR #{lane.pr}",
      pr_href: "#"
    }

  @doc """
  The Card on top of `data` (`of/1`) for the asked Card `top`: it stays on top while it has a lane; else the first lane
  comes to the top: the running Card of the lowest number, or the head of the build queue (conductor#575).
  """
  @spec top(map(), String.t() | nil) :: String.t() | nil
  def top(%{lanes: lanes}, top) do
    cards = Enum.map(lanes, & &1.card)
    if top in cards, do: top, else: List.first(cards)
  end

  @doc "The lane of `data` whose Lane card the Owner pressed, by its element id `id`, such as \"conductor-182\", or nil."
  @spec pressed(map(), String.t()) :: map() | nil
  def pressed(%{lanes: lanes}, id), do: Enum.find(lanes, &(&1.id == id))

  @doc """
  The assigns of the dependency tray (`ConductorWeb.LaneComponents.dependency_tray/1`) of `top`, the Card of the Lane
  card on top, from `data` (`of/1`): the Card's id, and the drawer of its milestone in the Milestones panel, with its
  place and its name (nil for a Card in no open milestone). Nil with no Lane on top.
  """
  @spec tray(map(), String.t() | nil) :: map() | nil
  def tray(_data, nil), do: nil

  def tray(%{lanes: lanes, milestones: rows}, top) do
    case Enum.find(lanes, &(&1.card == top)) do
      nil ->
        nil

      lane ->
        row = Enum.find(rows, &own?(&1, top))

        %{
          card: lane.id,
          milestone: row && %{place: row.place, name: row.name, drawer: row.id}
        }
    end
  end

  defp own?(row, card), do: match?(%{state: state} when state != :other, row.graph.nodes[card])

  # The rows of the Milestones panel (conductor#485): each open milestone, in priority order, with its place, its name,
  # the link of its page, its count, how many of its Cards run, and its graph (`ConductorWeb.MilestoneGraph`).
  defp milestones(roadmap, lanes, home) do
    graphs = roadmap[:graphs] || %{}
    ordered = roadmap |> open_milestones() |> priority(graphs, roadmap[:other_blockers] || %{})
    context = graph_context(roadmap, lanes, home, ordered)

    rows =
      for {{title, m}, place} <- Enum.with_index(ordered, 1),
          do: milestone_row({title, m, place}, Map.get(graphs, title, %{}), lanes, context)

    {rows, context}
  end

  # The rows of the Shipped panel (conductor#499): each closed milestone, newest close first, with the date of its close
  # in the Owner's day, and its graph as the Milestones panel draws it, but with no place. `context` is the one of the
  # open milestones, so a Card of an open milestone that a shipped Card waits on names its place.
  defp shipped(roadmap, lanes, context) do
    graphs = roadmap[:graphs] || %{}

    closed =
      for {title, %{state: "closed"} = m} <- roadmap[:milestones] || %{},
          do: {title, m}

    closed
    |> Enum.sort_by(fn {title, m} -> {-since_epoch(m[:closed_at]), title} end)
    |> Enum.with_index(1)
    |> Enum.map(&shipped_row(&1, graphs, lanes, context))
  end

  # One row of the Shipped panel: the row of the Milestones panel with no place, and with its close date.
  defp shipped_row({{title, m}, n}, graphs, lanes, context),
    do:
      {title, m, nil}
      |> milestone_row(Map.get(graphs, title, %{}), lanes, context)
      |> Map.merge(%{id: "shipped-#{n}", closed_on: closed_on(m[:closed_on])})

  # The seconds of a close, so the newer close sorts first; a close that the Sensor did not give sorts last.
  defp since_epoch(nil), do: 0
  defp since_epoch(at), do: DateTime.to_unix(at)

  # The close date of a milestone in the Owner's day (`StateKeeper.RoadmapRecorder`), as "Dec 16, 2026"; nil when the
  # Sensor gave none.
  defp closed_on(nil), do: nil
  defp closed_on(date), do: Calendar.strftime(date, "%b %-d, %Y")

  # What each milestone graph needs besides its Cards (`ConductorWeb.MilestoneGraph.context/0`), but its milestone. A
  # Draft shows its pill in the text color, as a Pending Card does (conductor#569).
  defp graph_context(roadmap, lanes, home, ordered),
    do: %{
      running: Map.new(lanes, &{&1.card, &1.pill}),
      number: &short(&1, home),
      draft: {elem(roadmap.draft, 0), :open},
      done: roadmap[:done] || roadmap.draft,
      other_blockers: roadmap[:other_blockers] || %{},
      places:
        ordered |> Enum.with_index(1) |> Map.new(fn {{title, _m}, place} -> {title, place} end)
    }

  defp open_milestones(roadmap),
    do:
      for(
        {title, m} <- roadmap[:milestones] || %{},
        Map.get(m, :state, "open") == "open",
        do: {title, m}
      )

  # One row of the panel: the milestone with its place, how many of its Cards run, and its graph.
  defp milestone_row({title, m, place}, held, lanes, context) do
    milestone = %{name: title, href: m[:url] || "#", closed: m.closed, total: m.open + m.closed}

    Map.merge(milestone, %{
      id: "milestone-#{place}",
      closed_on: nil,
      place: place,
      running: Enum.count(lanes, &Map.has_key?(held, &1.card)),
      still_open: still_open(m),
      graph: MilestoneGraph.of(held, Map.put(context, :milestone, milestone))
    })
  end

  # Each repo that holds the finished milestone `m` open, with the address of its milestone there (conductor#715). None
  # while one of its Cards is open, and none for a milestone with no Card yet.
  defp still_open(%{open: 0, closed: closed} = m) when closed > 0, do: m[:open_in] || []
  defp still_open(_unfinished), do: []

  # The open milestones `open`, each `{title, milestone}`, in priority order: a milestone comes before each milestone
  # whose Cards wait on its Cards; ties, and the milestones of a cycle, go by the oldest milestone first, the lowest
  # id. `graphs` holds the Cards of each milestone with the Cards they wait on, and `other_blockers` the milestone of
  # each Card outside them.
  defp priority(open, graphs, other_blockers) do
    milestone_of = milestone_of(graphs, other_blockers)
    titles = MapSet.new(open, &elem(&1, 0))

    before =
      for {title, _m} <- open,
          pair <- waits(graphs, title, milestone_of, titles),
          uniq: true,
          do: pair

    in_order(Enum.sort_by(open, &age/1), before, [])
  end

  # The function that gives the milestone of a Card: the milestone whose Cards hold it, or the milestone that the
  # Sensor read for a Card outside them.
  defp milestone_of(graphs, other_blockers) do
    owner = for {title, held} <- graphs, {card, _entry} <- held, into: %{}, do: {card, title}
    &(owner[&1] || get_in(other_blockers, [&1, :milestone]))
  end

  # Each `{first, title}`: a Card of the milestone `title` waits on a Card of the open milestone `first`.
  defp waits(graphs, title, milestone_of, titles),
    do:
      for(
        {_card, entry} <- Map.get(graphs, title, %{}),
        first <- Enum.map(entry.blockers, milestone_of),
        first != title and MapSet.member?(titles, first),
        do: {first, title}
      )

  defp in_order([], _before, placed), do: Enum.reverse(placed)

  defp in_order(left, before, placed) do
    waiting = MapSet.new(left, &elem(&1, 0))

    next =
      Enum.find(left, fn {title, _m} ->
        not Enum.any?(before, fn {first, then} ->
          then == title and MapSet.member?(waiting, first)
        end)
      end) || hd(left)

    in_order(List.delete(left, next), before, [next | placed])
  end

  # The age of a milestone: its id, then its title.
  defp age({title, m}), do: {m[:id] || 0, title}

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
  # (`Conductor.Core.ToDo`), names its Cause in its id. A capacity signal names itself in it too, since a list can hold
  # many of them (conductor#669).
  defp to_do(%{card: nil} = item, role, _titles, _now),
    do: %{
      dom_id: "#{list_id(role)}-#{no_card_id(item)}",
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

  # A list can hold several comments with no valid signature (conductor#760): each one names its comment in its id.
  defp no_card_id(%{cause: cause, comment: comment}), do: dom("#{cause} #{comment}")
  defp no_card_id(%{cause: cause, signal: signal}), do: dom("#{cause} #{signal}")
  defp no_card_id(%{cause: cause}), do: cause

  defp list_id(:owner), do: "owner-to-do"
  defp list_id(:tech_lead), do: "tech-lead-to-do"

  defp reason(%{waits_on: words, time_left: left}, :tech_lead) when is_integer(left),
    do: "#{sentence(words)}, #{duration(max(left, 0))} left of its budget"

  defp reason(%{waits_on: words}, _role), do: sentence(words)

  defp no_card_reason(%{step: step, commit: commit}),
    do: "Deploy of #{String.slice(commit, 0, 7)} failed at #{step}"

  defp no_card_reason(%{comment: comment, waits_on: _words} = item),
    do: item[:text] || "Find who wrote or changed #{comment}, then delete it"

  defp no_card_reason(%{failures: failures}), do: "#{failures} reads in a row failed"

  # An item that the TechLead did not see in time (`Conductor.Core.ToDo.not_acknowledged/2`) keeps no commit and no
  # failures: its text names what waits (conductor#358). A capacity item has no text of its own.
  defp no_card_reason(%{text: text}) when is_binary(text), do: text

  defp no_card_reason(%{signal: _signal}),
    do: "The TechLead brings a solution before the machine fails"

  defp since(%DateTime{} = since, %DateTime{} = now),
    do: duration(max(DateTime.diff(now, since), 0))

  defp since(_since, _now), do: ""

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
