defmodule ConductorWeb.ProgressRows do
  @moduledoc """
  What the Progress page read (`ConductorWeb.Progress`) in the words and numbers of its parts
  (`ConductorWeb.ScreenComponents`, conductor#182): each lane, each row of the two to-do lists, the burn-down and the
  measures (`ConductorWeb.ProgressMeasures`). Each time counts from the time of the last Clock Fact, which the lanes
  give.
  """

  alias ConductorWeb.ProgressMeasures

  # The newest days of the burn-down that its table shows.
  @shown_days 7

  # The Causes whose Stop needs the Owner: red on a lane (the color rule of the theme).
  @owner_causes ~w(owner-decision guard-refused blocked)

  @doc "The data of the page from `read`, what the Queries gave."
  @spec of(map()) :: map()
  def of(read) do
    titles = read.roadmap.titles

    %{
      lanes: for(lane <- read.lanes, do: lane(lane)),
      owner: for(item <- read.owner, do: to_do(item, :owner, titles, read.now)),
      tech_lead: for(item <- read.tech_lead, do: to_do(item, :tech_lead, titles, read.now)),
      roadmap: read.roadmap,
      burn_down: burn_down(read.days, read.roadmap.milestone),
      measures: ProgressMeasures.of(read.weeks)
    }
  end

  # The title of a lane comes from `Queries.Lanes` (`StateKeeper.ProgressView`), or is the Card when no Fact names it.
  defp lane(lane),
    do: %{
      card: number(lane.card),
      title: lane.title || lane.card,
      state: lane_state(lane),
      label: sentence(lane.words),
      time: duration(lane.seconds),
      seconds: lane.seconds,
      line: lane.line
    }

  defp lane_state(%{cause: nil}), do: :success
  defp lane_state(%{delayed?: true}), do: :error
  defp lane_state(%{cause: cause}) when cause in @owner_causes, do: :error

  defp lane_state(%{cause: cause}) when cause in ["session-not-ended", "engineer-waiting"],
    do: :idle

  defp lane_state(_lane), do: :warning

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

  # A time in a state, as the lanes and the to-do lists show it: "12 min", or "2 h 10 min" from one hour on; "–" when
  # Conductor cannot tell. The count-up of the lanes in the browser writes the same words (`ConductorWeb.ProgressLive`).
  defp duration(nil), do: "–"
  defp duration(seconds) when seconds < 3600, do: "#{div(seconds, 60)} min"
  defp duration(seconds), do: "#{div(seconds, 3600)} h #{rem(div(seconds, 60), 60)} min"

  # "waiting on CI" gives "Waiting on CI".
  defp sentence(words) do
    {first, rest} = String.split_at(words, 1)
    String.upcase(first) <> rest
  end

  @doc "The number of a Card, as the page names it in an element id: `conductor#182` gives `182`."
  @spec number(String.t()) :: String.t()
  def number(card), do: card |> String.split("#") |> List.last()
end
