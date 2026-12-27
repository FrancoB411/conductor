defmodule Conductor.Core.Measures do
  @moduledoc """
  The ten Performance measures of Conductor, as pure functions (conductor#94, conductor#581, conductor#611): how
  fast and how reliably Conductor moves Cards. The Owner decided them on 2026-12-18, with their goals, in `test/visual/designs/progress-motion.html`.
  Since conductor#671 each measure names one cause: the Owner reads what to fix, not only that a number is high.
  Each measure names its goal of dendral/guides `goals.md`, Speed or Reliability, and the Owner's target. Conductor
  computes each value from data it reads; no person types one.

  | Measure | What it counts | Goal | Target |
  |---|---|---|---|
  | `cards_merged` | The Cards that Gitea merged, per hour of the period. | Speed | 2 or more |
  | `queue_wait` | The median of the seconds that each merged Card waited in the Build queue for an Engineer. | Speed | under 1 h |
  | `build_to_merge` | The median of the seconds from the first start of each merged Card's Engineer to its merge, less its later waits in the Build queue. | Speed | under 2.5 h |
  | `ci_rounds` | The CI rounds per merged Card. | Speed | 3 or fewer |
  | `ci_round_minutes` | The 90th percentile of the minutes of each CI round of the merged Cards. | Speed | under 7 min |
  | `page_load` | The 90th percentile of the seconds of the background load of each page. | Speed | under 2 s |
  | `delays` | The Stops that became a Delay in the period, and that the Owner ends. | Reliability | 0 |
  | `change_failure_rate` | The share of the merges that failed. | Reliability | under 15% |
  | `owner_messages_per_card` | The lines that the Owner typed in the TechLead chat, per merged Card. | Reliability | under 1 |
  | `rule_breaks_per_100` | The rule breaks per 100 sentences that the TechLead and the Engineers wrote (`Conductor.Core.ReplyScan.legibility/1`, conductor#596). | Reliability | under 2 |

  **A wait in the Build queue** is an `engineer-waiting` Stop. A Card that Conductor started with no such Stop waited 0
  seconds. A Card with no Stop and no start in the Action log has no data.

  **A CI round** is one `ci-running` Stop that CI ends (`Conductor.Core.Stops.ender/1`): the wait on the CI of one push
  (conductor#747). A Stop past "No CI started after" waits on the TechLead, as no CI ran, so it is no round.

  **A failed change** is a merge with one of these results. A merge with two of them counts once:

  1. Its Deploy failed, or a RollBack followed it. Conductor records the commit of each one (`failed_deploys`).
  2. Its merge commit on master has a red status, such as the smoke test that the Check `Shipped` reads.
  3. The next result of a CI job of master is red. A CI job of master tests all that merged since its last result. So
     each merge takes the first result of each job at its own commit or at a later merge commit of its repo. The nightly run
     gives such a result to the newest commit only. A merge with no result yet counts as not failed.

  A measure with no data is `:not_measured`, never zero: a period with no merge has no wait, no build
  time, no CI rounds and no change failure rate, and a period with no CI round has no minutes per round. A chat log that
  Conductor could not read has no Owner messages, and an hour with no page load has no page load time. A period with
  no sentence, or with texts that Conductor could not read, has no rule breaks per 100 sentences. A count is still
  a count: a period with no merge has 0 Cards merged.

  `hourly/2` slices the tray's window, the last 24 hours (`today/1`, conductor#619), into hours. The two counts,
  `cards_merged` and `delays`, and `page_load` cover only their hour. `hourly/2` computes the others from the Cards
  merged from the start of the window to the end of that hour, or the sentences that the sessions wrote in that
  time. So a line has no gap at an hour with no merge, and a chart is not empty after midnight.
  A saved period is a day or an ISO week of the Owner's time zone. It starts at the Owner's midnight
  (`Conductor.Core.OwnerTime.start_of_day/1`), and its `from` and `to` stay UTC times. A day at a summer-time switch
  lasts 23 or 25 hours.
  """

  alias Conductor.Core.Events.MeasuresChanged
  alias Conductor.Core.OwnerTime
  alias Conductor.Core.Stops

  @typedoc """
  One merge of the period: its Card, the time that Gitea merged it, its merge commit on master (nil for none), the
  combined state of master's statuses on that commit, and the result of each CI job that ended on it, by the job's name.
  """
  @type merge :: %{
          card: String.t(),
          merged_at: DateTime.t(),
          commit: String.t() | nil,
          ci: String.t() | nil,
          jobs: %{String.t() => :passed | :failed}
        }

  @typedoc "One Stop that became a Delay: its Cause, its text, which tells who ends it, and the time it became a Delay."
  @type delay :: %{
          required(:cause) => String.t(),
          required(:text) => String.t() | nil,
          required(:delayed_at) => DateTime.t(),
          optional(atom()) => term()
        }

  @typedoc "One Stop of a merged Card: its Card, its Cause and its times (an open Stop has no end)."
  @type stop :: Conductor.Core.PunchList.stop()

  @typedoc """
  The data of one period: its times; the merges that Gitea made in it; the first start of the Engineer of each merged
  Card; the Stops of the merged Cards; each Stop that became a Delay; the commit of each Deploy that failed or that
  a RollBack followed; and the time of each line that the Owner typed in the
  TechLead chat (`:not_measured` when Conductor could not read the chat log); and each page load, as the start of its
  hour and its seconds (conductor#611). It also has the time, the count of sentences and the count of rule breaks of
  each text of the TechLead and the Engineers (conductor#596). The functions keep only the data of the period.
  """
  @type inputs :: %{
          required(:from) => DateTime.t(),
          required(:to) => DateTime.t(),
          required(:merges) => [merge()],
          required(:starts) => %{String.t() => DateTime.t()},
          required(:stops) => [stop()],
          required(:delays) => [delay()],
          required(:failed_deploys) => [String.t()],
          required(:owner_messages) => [DateTime.t()] | :not_measured,
          optional(:page_loads) => [{DateTime.t(), number()}] | :not_measured,
          optional(:texts) => [text()] | :not_measured,
          optional(atom()) => term()
        }

  @typedoc "One text that a session wrote: its time, its count of sentences and its count of rule breaks (conductor#596)."
  @type text :: {DateTime.t(), non_neg_integer(), non_neg_integer()}

  @typedoc "One measure: its name, its value (`:not_measured` for no data), its goal and its target."
  @type measure :: %{name: String.t(), value: term(), goal: String.t(), target: number()}

  @typedoc """
  The measures of one hour of the tray's window: the start of that hour, its hour on the Owner's clock
  (`Conductor.Core.OwnerTime.hour/1`), and its measures.
  """
  @type point :: %{at: DateTime.t(), hour: 0..23, measures: [measure()]}

  @typedoc "One period: its name, such as `2026-12-06` or `2026-W49`, its start and its end."
  @type period :: %{period: String.t(), from: DateTime.t(), to: DateTime.t()}

  @typedoc "The Cards merged on one day of the Owner, nil for a day with no saved count (conductor#733)."
  @type day_count :: %{day: Date.t(), cards: non_neg_integer() | nil}

  # The Owner's target of each measure, in the units of its value: Cards per hour, seconds, a count, minutes, a share,
  # a count per Card and a count per 100 sentences. The targets of the split measures add up to the Owner's old totals
  # (conductor#671): 3.5 h from Build to merge is 1 h of wait and 2.5 h of work, and 20 min of CI per Card is 3 rounds
  # of under 7 min.
  @targets [
    {"cards_merged", "Speed", 2},
    {"queue_wait", "Speed", 3600},
    {"build_to_merge", "Speed", 9000},
    {"ci_rounds", "Speed", 3},
    {"ci_round_minutes", "Speed", 7},
    {"page_load", "Speed", 2},
    {"delays", "Reliability", 0},
    {"change_failure_rate", "Reliability", 0.15},
    {"owner_messages_per_card", "Reliability", 1},
    {"rule_breaks_per_100", "Reliability", 2}
  ]

  # The one period name of the tray's window, the last 24 hours.
  @window "last-24-hours"

  # The full days of "Cards done per day", before today.
  @full_days 29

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
  The last 29 full days of the Owner before the day of `now`, the oldest first (conductor#733). With today, they are
  the 30 days of "Cards done per day".

      iex> days = Conductor.Core.Measures.full_days(~U[2026-12-23 15:00:00Z])
      iex> {hd(days), List.last(days), length(days)}
      {~D[2026-11-24], ~D[2026-12-22], 29}
  """
  @spec full_days(DateTime.t()) :: [Date.t()]
  def full_days(now) do
    today = OwnerTime.today(now)
    Enum.map(-@full_days..-1//1, &Date.add(today, &1))
  end

  @doc """
  The Cards merged on each day of `days`, from `saved`, the saved values of each day by the name of their measure
  (conductor#733). A day with no saved count has nil. `cards_merged` is the count per hour, so it counts times the hours
  of the day: 23 or 25 at a summer-time switch. A day that Conductor saved before conductor#581 has `deploy_frequency`,
  the count of the day.

      iex> days = [~D[2026-12-15], ~D[2026-12-16], ~D[2026-12-22]]
      iex> saved = %{~D[2026-12-15] => %{"deploy_frequency" => 20.0}, ~D[2026-12-22] => %{"cards_merged" => 0.79}}
      iex> for %{cards: cards} <- Conductor.Core.Measures.cards_per_day(days, saved), do: cards
      [20, nil, 19]
  """
  @spec cards_per_day([Date.t()], %{Date.t() => %{String.t() => term()}}) :: [day_count()]
  def cards_per_day(days, saved),
    do: for(day <- days, do: %{day: day, cards: cards_on(day, saved[day])})

  defp cards_on(day, %{"cards_merged" => per_hour}),
    do: round(per_hour * hours(%{from: start(day), to: start(Date.add(day, 1))}))

  defp cards_on(_day, %{"deploy_frequency" => count}), do: round(count)
  defp cards_on(_day, nil), do: nil

  @doc """
  The Event of the today Fact going from `saved` to `today` (conductor#582). It gives one `MeasuresChanged` when
  `today` has another window, other merges, other results of master on them, other Owner lines or other texts than
  `saved`. The window moves at each new hour (conductor#619), so an open page gains the new hour and rolls "Merged today" at midnight. It gives none for nil. The
  end of the read (`to`) changes at each read, so it gives no Event. New page loads give no Event (conductor#611).
  Each load of the Progress page records one, so an Event would make each open page load again at each read, without
  end. The page shows them at its next load.
  """
  @spec changed(struct() | nil, struct() | nil) :: [MeasuresChanged.t()]
  def changed(_saved, nil), do: []

  def changed(saved, today),
    do: if(key(saved) == key(today), do: [], else: [%MeasuresChanged{period: today.period}])

  defp key(nil), do: nil
  defp key(fact), do: {fact.period, fact.from, fact.merges, fact.owner_messages, fact.texts}

  @doc "The ten measures of the period of `inputs`, in the order of the table above."
  @spec compute(inputs()) :: [measure()]
  def compute(inputs) do
    merges =
      for merge <- with_next_jobs(inputs.merges), within?(merge.merged_at, inputs), do: merge

    cards = merges |> Enum.map(& &1.card) |> Enum.uniq()

    for {name, goal, target} <- @targets,
        do: %{name: name, value: value(name, merges, cards, inputs), goal: goal, target: target}
  end

  defp value("cards_merged", _merges, cards, inputs), do: ratio(length(cards), hours(inputs))
  defp value("queue_wait", _merges, cards, inputs), do: queue_wait(cards, inputs)
  defp value("build_to_merge", merges, _cards, inputs), do: build_to_merge(merges, inputs)
  defp value("ci_rounds", _merges, cards, inputs), do: per_card(rounds(cards, inputs), cards)
  defp value("ci_round_minutes", _merges, cards, inputs), do: minutes(rounds(cards, inputs))

  defp value("page_load", _merges, _cards, inputs),
    do: page_load(Map.get(inputs, :page_loads, []), inputs)

  defp value("delays", _merges, _cards, inputs),
    do:
      Enum.count(inputs.delays, &(within?(&1.delayed_at, inputs) and Stops.ender(&1) == "owner"))

  defp value("change_failure_rate", merges, _cards, inputs),
    do: failure_rate(merges, inputs.failed_deploys)

  defp value("owner_messages_per_card", _merges, _cards, %{owner_messages: :not_measured}),
    do: :not_measured

  defp value("owner_messages_per_card", _merges, cards, inputs),
    do: inputs.owner_messages |> Enum.filter(&within?(&1, inputs)) |> per_card(cards)

  defp value("rule_breaks_per_100", _merges, _cards, inputs),
    do: rule_breaks(Map.get(inputs, :texts, []), inputs)

  @doc """
  The measures of each hour of the period of `inputs`, from its start to `now`, the oldest hour first. Each hour has
  its hour on the Owner's clock. The two counts and `page_load` cover only their hour. The others are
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

  # The median of the seconds that each merged Card waited in the Build queue. A Card with no wait and no start of its
  # Engineer has no data.
  defp queue_wait(cards, inputs) do
    times =
      for card <- cards,
          waits = stops(card, "engineer-waiting", inputs),
          waits != [] or is_map_key(inputs.starts, card),
          do: total(waits, inputs)

    median(times)
  end

  # The median of the seconds from the first start of the Engineer of each merged Card to its merge. A Card can wait in
  # the Build queue again after that start (conductor#654): `queue_wait` counts that wait, so this measure does not. A
  # Card with no start does not count.
  defp build_to_merge(merges, inputs) do
    times =
      for merge <- merges, start = inputs.starts[merge.card] do
        waits =
          for stop <- stops(merge.card, "engineer-waiting", inputs),
              DateTime.compare(stop.began_at, start) != :lt,
              do: stop

        DateTime.diff(merge.merged_at, start) - total(waits, inputs)
      end

    median(times)
  end

  # The seconds of each CI round of the Cards of `cards`.
  defp rounds(cards, inputs) do
    for card <- cards,
        stop <- stops(card, "ci-running", inputs),
        Stops.ender(stop) == "ci",
        do: seconds(stop, inputs)
  end

  defp minutes([]), do: :not_measured
  defp minutes(rounds), do: ratio(p90(rounds), 60)

  defp stops(card, cause, inputs),
    do: for(%{card: ^card, cause: ^cause} = stop <- inputs.stops, do: stop)

  defp total(stops, inputs), do: stops |> Enum.map(&seconds(&1, inputs)) |> Enum.sum()

  defp seconds(stop, %{to: to}), do: DateTime.diff(stop.ended_at || to, stop.began_at)

  # The 90th percentile of the seconds of each page load of the period.
  defp page_load(:not_measured, _inputs), do: :not_measured

  defp page_load(loads, inputs) do
    case for({at, seconds} <- loads, within?(at, inputs), do: seconds) do
      [] -> :not_measured
      seconds -> Float.round(p90(seconds) * 1.0, 2)
    end
  end

  # The rule breaks per 100 sentences of the texts of the period (conductor#596).
  defp rule_breaks(:not_measured, _inputs), do: :not_measured

  defp rule_breaks(texts, inputs) do
    counts = for {at, sentences, breaks} <- texts, within?(at, inputs), do: {sentences, breaks}

    case Enum.sum_by(counts, &elem(&1, 0)) do
      0 -> :not_measured
      sentences -> ratio(100 * Enum.sum_by(counts, &elem(&1, 1)), sentences)
    end
  end

  defp failure_rate([], _failed_deploys), do: :not_measured

  defp failure_rate(merges, failed_deploys),
    do: ratio(Enum.count(merges, &failed?(&1, failed_deploys)), length(merges))

  # True when the change of `merge` failed: the rule of the moduledoc.
  defp failed?(merge, failed_deploys),
    do:
      merge.commit in failed_deploys or merge.ci in ["failure", "error"] or
        :failed in Map.values(merge.next_jobs)

  # Each merge with `next_jobs`, the next result of each CI job of master: the result on its own commit, else the first
  # one on a later merge commit of its repo. It goes from the newest merge back, and keeps the results of each repo.
  defp with_next_jobs(merges) do
    {merges, _by_repo} =
      merges
      |> Enum.sort_by(& &1.merged_at, {:desc, DateTime})
      |> Enum.map_reduce(%{}, fn merge, by_repo ->
        [repo | _number] = String.split(merge.card, "#")
        next = by_repo |> Map.get(repo, %{}) |> Map.merge(merge.jobs)
        {Map.put(merge, :next_jobs, next), Map.put(by_repo, repo, next)}
      end)

    merges
  end

  defp per_card(_items, []), do: :not_measured
  defp per_card(items, cards), do: ratio(length(items), length(cards))

  defp ratio(count, of), do: Float.round(count / of, 2)

  # The median of `values`: the middle one, or the mean of the two middle ones, rounded down. No value has no median.
  defp median([]), do: :not_measured

  defp median(values) do
    sorted = Enum.sort(values)
    middle = div(length(sorted), 2)

    if rem(length(sorted), 2) == 1,
      do: Enum.at(sorted, middle),
      else: div(Enum.at(sorted, middle - 1) + Enum.at(sorted, middle), 2)
  end

  @doc """
  The 90th percentile of `values`, at least one, by the nearest rank: the smallest value that 90% of the values do not
  pass. `Conductor.Core.CiCatalog` takes it for the CI jobs too (conductor#670).

      iex> Conductor.Core.Measures.p90(Enum.to_list(1..20))
      18
  """
  @spec p90([number(), ...]) :: number()
  def p90(values) do
    sorted = Enum.sort(values)
    # The rank is 90% of the count, rounded up, in whole numbers.
    Enum.at(sorted, div(length(sorted) * 9 + 9, 10) - 1)
  end
end
