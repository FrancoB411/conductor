defmodule Conductor.Core.Measures do
  @moduledoc """
  The seven Performance measures of Conductor, as pure functions (conductor#94, conductor#581, conductor#611): how
  fast and how reliably Conductor moves Cards. The Owner decided them on 2026-12-18, with their goals, in `test/visual/designs/progress-motion.html`.
  Each measure names its goal of dendral/guides `goals.md`, Speed or Reliability, and the Owner's target. Conductor
  computes each value from data it reads; no person types one.

  | Measure | What it counts | Goal | Target |
  |---|---|---|---|
  | `cards_merged` | The Cards that Gitea merged, per hour of the period. | Speed | 2 or more |
  | `lead_time` | The median of the seconds from the start of each merged Card to its merge. | Speed | under 3.5 h |
  | `ci_wait` | The 90th percentile of the seconds of the `ci-running` Stops of each merged Card. | Speed | under 20 min |
  | `page_load` | The 90th percentile of the seconds of the background load of each page. | Speed | under 2 s |
  | `delays` | The Stops that became a Delay in the period. | Reliability | 0 |
  | `change_failure_rate` | The share of the merges whose merge commit on master has a red status. | Reliability | under 15% |
  | `owner_messages_per_card` | The lines that the Owner typed in the TechLead chat, per merged Card. | Reliability | under 1 |

  The start of a Card is its first move into Build in the Action log, or, for a Card that the Owner dragged into Build,
  the first start of its Engineer. Each merge deploys, so a red master after a merge is a failed change; a merge commit
  whose CI still runs counts as not red.

  A measure with no data is `:not_measured`, never zero: a period with no merge has no lead time, a chat log that
  Conductor could not read has no Owner messages, and an hour with no page load has no page load time. A count stays
  a count: a period with no merge has 0 Cards merged.

  `hourly/2` slices the tray's window, the last 24 hours (`today/1`, conductor#619), into hours. The two counts,
  `cards_merged` and `delays`, and `page_load` cover only their hour. The four others cover the Cards merged from the
  start of the window to the end of that hour. So an hour with no merge breaks no line, and midnight empties no chart.
  A saved period is a day or an ISO week of the Owner's time zone. It starts at the Owner's midnight
  (`Conductor.Core.OwnerTime.start_of_day/1`), and its `from` and `to` stay UTC times. A day at a summer-time switch
  lasts 23 or 25 hours.
  """

  alias Conductor.Core.Events.MeasuresChanged
  alias Conductor.Core.OwnerTime

  @typedoc "One merge of the period: its Card, the time that Gitea merged it, and the combined state of master's statuses on its merge commit."
  @type merge :: %{card: String.t(), merged_at: DateTime.t(), ci: String.t() | nil}

  @typedoc "One Stop of a merged Card: its Card, its Cause and its times (an open Stop has no end)."
  @type stop :: Conductor.Core.PunchList.stop()

  @typedoc """
  The data of one period: its times; the merges that Gitea made in it; the start of each merged Card; the Stops of the
  merged Cards; the time of each Stop that became a Delay; and the time of each line that the Owner typed in the
  TechLead chat (`:not_measured` when the chat log was not read); and each page load, as the start of its hour and its
  seconds (conductor#611). The functions keep only what falls in the period.
  """
  @type inputs :: %{
          required(:from) => DateTime.t(),
          required(:to) => DateTime.t(),
          required(:merges) => [merge()],
          required(:starts) => %{String.t() => DateTime.t()},
          required(:stops) => [stop()],
          required(:delays) => [DateTime.t()],
          required(:owner_messages) => [DateTime.t()] | :not_measured,
          optional(:page_loads) => [{DateTime.t(), number()}] | :not_measured,
          optional(atom()) => term()
        }

  @typedoc "One measure: its name, its value (`:not_measured` for no data), its goal and its target."
  @type measure :: %{name: String.t(), value: term(), goal: String.t(), target: number()}

  @typedoc """
  The measures of one hour of the tray's window: the start of that hour, its hour on the Owner's clock
  (`Conductor.Core.OwnerTime.hour/1`), and its measures.
  """
  @type point :: %{at: DateTime.t(), hour: 0..23, measures: [measure()]}

  @typedoc "One period: its name, such as `2026-12-06` or `2026-W49`, its start and its end."
  @type period :: %{period: String.t(), from: DateTime.t(), to: DateTime.t()}

  # The Owner's target of each measure, in the units of its value: Cards per hour, seconds, a count, a share and a
  # count per Card.
  @targets [
    {"cards_merged", "Speed", 2},
    {"lead_time", "Speed", 12_600},
    {"ci_wait", "Speed", 1200},
    {"page_load", "Speed", 2},
    {"delays", "Reliability", 0},
    {"change_failure_rate", "Reliability", 0.15},
    {"owner_messages_per_card", "Reliability", 1}
  ]

  # The one period name of the tray's window, the last 24 hours.
  @window "last-24-hours"

  # The measures that count only what falls in their own hour.
  @own_hour ~w(cards_merged delays page_load)

  @doc """
  The periods whose measures the first Clock Fact after their end saves: the Owner's day before the Owner's day of
  `now`, and the ISO week before the week of that day. Each period starts at the Owner's midnight, 05:00 UTC in
  winter and 04:00 UTC in summer for America/New_York.

      iex> Conductor.Core.Measures.due(~U[2026-12-07 06:00:00Z])
      [
        %{period: "2026-12-06", from: ~U[2026-12-06 05:00:00Z], to: ~U[2026-12-07 05:00:00Z]},
        %{period: "2026-W49", from: ~U[2026-11-30 05:00:00Z], to: ~U[2026-12-07 05:00:00Z]}
      ]

  At 01:00 UTC on Monday, the Owner's Sunday evening, the day of `now` is still Sunday:

      iex> Conductor.Core.Measures.due(~U[2026-12-07 01:00:00Z])
      [
        %{period: "2026-12-05", from: ~U[2026-12-05 05:00:00Z], to: ~U[2026-12-06 05:00:00Z]},
        %{period: "2026-W48", from: ~U[2026-11-23 05:00:00Z], to: ~U[2026-11-30 05:00:00Z]}
      ]
  """
  @spec due(DateTime.t()) :: [period()]
  def due(now) do
    today = OwnerTime.today(now)
    yesterday = Date.add(today, -1)
    monday = Date.add(Date.beginning_of_week(today), -7)
    {year, week} = :calendar.iso_week_number(Date.to_erl(monday))

    [
      %{period: Date.to_iso8601(yesterday), from: start(yesterday), to: start(today)},
      %{
        period: "#{year}-W#{String.pad_leading("#{week}", 2, "0")}",
        from: start(monday),
        to: start(Date.add(monday, 7))
      }
    ]
  end

  @doc """
  The window of the tray until `now`, the last 24 hours (conductor#619). It starts at the start of the UTC hour of
  `now` less 23 hours, so the hour of `now` is the 24th. In a zone of whole-hour offsets, such as America/New_York,
  each hour of the window is an hour of the Owner's clock too. The today Fact keeps the one period name
  `last-24-hours` for each window. So the newest read of the Measures Sensor always replaces the Fact before it.

      iex> Conductor.Core.Measures.today(~U[2026-12-17 15:30:00Z])
      %{period: "last-24-hours", from: ~U[2026-12-16 16:00:00Z], to: ~U[2026-12-17 15:30:00Z]}
  """
  @spec today(DateTime.t()) :: period()
  def today(now) do
    hour = %{DateTime.truncate(now, :second) | minute: 0, second: 0}
    %{period: @window, from: DateTime.add(hour, -23 * 3600), to: now}
  end

  defp start(date), do: OwnerTime.start_of_day(date)

  @doc """
  The Event of the today Fact going from `saved` to `today` (conductor#582). It gives one `MeasuresChanged` when
  `today` holds another window, other merges or other Owner lines than `saved`. The window moves at each new hour
  (conductor#619), so an open page gains the new hour and rolls "Merged today" at midnight. It gives none for nil. The
  end of the read (`to`) changes at each read, so it gives no Event. New page loads give no Event (conductor#611).
  Each load of the Progress page records one, so an Event would make each open page load again at each read, without
  end. The page shows them at its next load.
  """
  @spec changed(struct() | nil, struct() | nil) :: [MeasuresChanged.t()]
  def changed(_saved, nil), do: []

  def changed(saved, today),
    do: if(key(saved) == key(today), do: [], else: [%MeasuresChanged{period: today.period}])

  defp key(nil), do: nil
  defp key(fact), do: {fact.period, fact.from, fact.merges, fact.owner_messages}

  @doc "The seven measures of the period of `inputs`, in the order of the table above."
  @spec compute(inputs()) :: [measure()]
  def compute(inputs) do
    merges = for merge <- inputs.merges, within?(merge.merged_at, inputs), do: merge
    cards = merges |> Enum.map(& &1.card) |> Enum.uniq()

    for {name, goal, target} <- @targets,
        do: %{name: name, value: value(name, merges, cards, inputs), goal: goal, target: target}
  end

  defp value("cards_merged", _merges, cards, inputs), do: ratio(length(cards), hours(inputs))
  defp value("lead_time", merges, _cards, inputs), do: lead_time(merges, inputs.starts)
  defp value("ci_wait", _merges, cards, inputs), do: ci_wait(cards, inputs)

  defp value("page_load", _merges, _cards, inputs),
    do: page_load(Map.get(inputs, :page_loads, []), inputs)

  defp value("delays", _merges, _cards, inputs),
    do: Enum.count(inputs.delays, &within?(&1, inputs))

  defp value("change_failure_rate", merges, _cards, _inputs), do: failure_rate(merges)

  defp value("owner_messages_per_card", _merges, cards, inputs),
    do: per_card(inputs.owner_messages, cards, inputs)

  @doc """
  The measures of each hour of the period of `inputs`, from its start to `now`, the oldest hour first. Each hour has
  its hour on the Owner's clock. The two counts and `page_load` cover only their hour. The four others are
  `compute/1` of the inputs from the start of the period to the end of that hour.
  """
  @spec hourly(inputs(), DateTime.t()) :: [point()]
  def hourly(%{from: from} = inputs, now) do
    for hour <- 0..max(div(DateTime.diff(now, from), 3600), 0)//1 do
      at = DateTime.add(from, hour * 3600)
      ends = DateTime.add(at, 3600)
      own = compute(%{inputs | from: at, to: ends})
      since = compute(%{inputs | to: ends})
      %{at: at, hour: OwnerTime.hour(at), measures: Enum.zip_with(own, since, &of_hour/2)}
    end
  end

  # The measure of an hour: a count of that hour only, or the measure since the start of the period.
  defp of_hour(%{name: name} = own, _since) when name in @own_hour, do: own
  defp of_hour(_own, since), do: since

  defp within?(at, %{from: from, to: to}),
    do: DateTime.compare(at, from) != :lt and DateTime.compare(at, to) == :lt

  # The hours of the period, at least one: a day at a summer-time switch has 23 or 25.
  defp hours(%{from: from, to: to}), do: max(round(DateTime.diff(to, from) / 3600), 1)

  # The median of the seconds from the start of each merged Card to its merge; a Card with no start does not count.
  defp lead_time(merges, starts) do
    times =
      for merge <- merges, start = starts[merge.card], do: DateTime.diff(merge.merged_at, start)

    if times == [], do: :not_measured, else: median(times)
  end

  # The 90th percentile of the CI wait of each merged Card: the sum of its `ci-running` Stops.
  defp ci_wait([], _inputs), do: :not_measured

  defp ci_wait(cards, %{stops: stops, to: to}) do
    waits =
      for card <- cards do
        for(
          %{card: ^card, cause: "ci-running"} = stop <- stops,
          do: DateTime.diff(stop.ended_at || to, stop.began_at)
        )
        |> Enum.sum()
      end

    p90(waits)
  end

  # The 90th percentile of the seconds of each page load of the period.
  defp page_load(:not_measured, _inputs), do: :not_measured

  defp page_load(loads, inputs) do
    case for({at, seconds} <- loads, within?(at, inputs), do: seconds) do
      [] -> :not_measured
      seconds -> Float.round(p90(seconds) * 1.0, 2)
    end
  end

  defp failure_rate([]), do: :not_measured

  defp failure_rate(merges),
    do: ratio(Enum.count(merges, &(&1.ci in ["failure", "error"])), length(merges))

  defp per_card(:not_measured, _cards, _inputs), do: :not_measured
  defp per_card(_messages, [], _inputs), do: :not_measured

  defp per_card(messages, cards, inputs),
    do: ratio(Enum.count(messages, &within?(&1, inputs)), length(cards))

  defp ratio(count, of), do: Float.round(count / of, 2)

  # The median of `values`: the middle one, or the mean of the two middle ones, rounded down.
  defp median(values) do
    sorted = Enum.sort(values)
    middle = div(length(sorted), 2)

    if rem(length(sorted), 2) == 1,
      do: Enum.at(sorted, middle),
      else: div(Enum.at(sorted, middle - 1) + Enum.at(sorted, middle), 2)
  end

  # The 90th percentile of `values` by the nearest rank: the smallest value that 90% of the values do not pass.
  defp p90(values) do
    sorted = Enum.sort(values)
    # The rank is 90% of the count, rounded up, in whole numbers.
    Enum.at(sorted, div(length(sorted) * 9 + 9, 10) - 1)
  end
end
