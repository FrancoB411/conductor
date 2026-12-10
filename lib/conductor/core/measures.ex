defmodule Conductor.Core.Measures do
  @moduledoc """
  The Performance measures of Conductor, as pure functions (conductor#94): how fast and how reliably Conductor moves
  Cards, each day and each week. The Owner approved the list on 2026-12-04: the four DORA metrics (https://dora.dev),
  Owner touches per card and tokens per card; and on 2026-12-05, Owner messages per merged card and the Owner's moves
  and merges of reversible Cards. Each measure names its goal of dendral/guides `goals.md`, Speed or Reliability, and
  its target when the Owner set one. Conductor computes each value from data it records; no person types one.

  | Measure | What it counts | Goal | Target |
  |---|---|---|---|
  | `lead_time` | From the move into Build to the merge of each merged Card: the median and the slowest Card. | Speed | |
  | `deploy_frequency` | The merges whose Deploy did not fail, per day. | Speed | |
  | `change_failure_rate` | The share of merges that a revert, a fix or a failed Deploy follows. | Reliability | |
  | `time_to_restore` | How long each Stop that ended lasted: the median and the longest. | Reliability | |
  | `owner_touches_per_card` | The Stops the Owner ended, the Owner's moves and merges, per merged Card. | Reliability | |
  | `tokens_per_card` | The tokens of the Engineer sessions of each merged Card, per Card. | Speed | |
  | `owner_messages_per_card` | The lines the Owner typed in the TechLead chat, per merged Card. | Reliability | about 2 |
  | `owner_moves` | The Owner's moves of the merged reversible Cards. | Reliability | 0 |
  | `owner_merges` | The Owner's merges of reversible Cards. | Reliability | 0 |

  A measure with no data is `:not_measured`, never zero: a period with no merge has no lead time, and a merged Card
  with no recorded session has no token count (the Card's rule; card 117 records them). A count stays a count: a
  period with no merge has 0 Owner moves.

  A revert or a fix follows a merge when a later merge has a title that starts with `Revert` or `Fix` and names the
  merged Card, such as `Revert "Feature A (conductor#12)"`. A period is a day or an ISO week of the Owner's time zone
  (conductor#417): it starts at the Owner's midnight (`Conductor.Core.OwnerTime.start_of_day/1`), and its `from` and
  `to` stay UTC times. A day at a summer-time switch lasts 23 or 25 hours.
  """

  alias Conductor.Core.OwnerTime

  @typedoc "One merge of the period: its Card, its title, its times, whether it is reversible, and whether its Deploy failed."
  @type merge :: %{
          required(:card) => String.t(),
          required(:title) => String.t() | nil,
          required(:build_at) => DateTime.t(),
          required(:merged_at) => DateTime.t(),
          required(:reversible) => boolean(),
          required(:deploy_failed) => boolean(),
          optional(atom()) => term()
        }

  @typedoc "What the Git host tells of a merged Card: the Owner's moves of it, and whether the Owner merged it."
  @type history :: %{owner_moves: non_neg_integer(), owner_merged?: boolean()}

  @typedoc """
  The data of one period: its name and times; its merges; each later merge, for the reverts and fixes; the Stops that
  ended in it; the tokens of each merged Card that has a recorded session; the history of each merged Card; and the
  count of the lines that the Owner typed in the TechLead chat (`:not_measured` when the chat log was not read).
  """
  @type inputs :: %{
          period: String.t(),
          from: DateTime.t(),
          to: DateTime.t(),
          merges: [merge()],
          later: [%{title: String.t() | nil, merged_at: DateTime.t()}],
          stops: [%{required(:ended_by) => String.t() | nil, optional(atom()) => term()}],
          tokens: %{String.t() => non_neg_integer()},
          histories: %{String.t() => history()},
          owner_messages: non_neg_integer() | :not_measured
        }

  @typedoc "One measure: its name, its value (`:not_measured` for no data), its goal and its target (nil for none)."
  @type measure :: %{name: String.t(), value: term(), goal: String.t(), target: integer() | nil}

  @typedoc "One period: its name, such as `2026-12-06` or `2026-W49`, its start and its end."
  @type period :: %{period: String.t(), from: DateTime.t(), to: DateTime.t()}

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

  defp start(date), do: OwnerTime.start_of_day(date)

  @doc """
  The ISO week `week`, such as `2026-W49`, and the `count - 1` weeks before it, the oldest first: the weeks of the
  trend on the Progress page (conductor#182). A year with 53 weeks counts its week 53.

      iex> Conductor.Core.Measures.weeks("2026-W49", 4)
      ["2026-W46", "2026-W47", "2026-W48", "2026-W49"]
      iex> Conductor.Core.Measures.weeks("2027-W01", 2)
      ["2026-W53", "2027-W01"]
  """
  @spec weeks(String.t(), pos_integer()) :: [String.t()]
  def weeks(week, count) do
    [year, number] = String.split(week, "-W")
    # 4 January is always in week 1, so the Monday of week 1 is the Monday of its week.
    first = Date.beginning_of_week(Date.new!(String.to_integer(year), 1, 4))
    monday = Date.add(first, 7 * (String.to_integer(number) - 1))

    for back <- (count - 1)..0//-1 do
      {year, number} = :calendar.iso_week_number(Date.to_erl(Date.add(monday, -7 * back)))
      "#{year}-W#{String.pad_leading("#{number}", 2, "0")}"
    end
  end

  @doc "The measures of the period of `inputs`, in the order of the table above."
  @spec compute(inputs()) :: [measure()]
  def compute(inputs), do: dora(inputs) ++ owner(inputs)

  # The four DORA metrics and the tokens per card.
  defp dora(%{merges: merges} = inputs),
    do: [
      measure("lead_time", lead_time(merges), "Speed"),
      measure("deploy_frequency", deploy_frequency(merges, inputs), "Speed"),
      measure("change_failure_rate", failure_rate(merges, inputs.later), "Reliability"),
      measure("time_to_restore", time_to_restore(inputs.stops), "Reliability"),
      measure("owner_touches_per_card", owner_touches(inputs), "Reliability"),
      measure("tokens_per_card", tokens(merges, inputs.tokens), "Speed")
    ]

  # The Owner's messages, moves and merges of the reversible Cards, each with its target.
  defp owner(%{merges: merges} = inputs) do
    reversible = for merge <- merges, merge.reversible, do: merge

    [
      measure(
        "owner_messages_per_card",
        per_card(inputs.owner_messages, reversible),
        "Reliability",
        2
      ),
      measure("owner_moves", owner_moves(reversible, inputs.histories), "Reliability", 0),
      measure("owner_merges", owner_merges(reversible, inputs.histories), "Reliability", 0)
    ]
  end

  # The Stops that the Owner ended, and the Owner's moves and merges, per merged Card.
  defp owner_touches(%{merges: merges, histories: histories, stops: stops}) do
    owner_stops = Enum.count(stops, &(&1.ended_by == "owner"))

    per_card(
      owner_stops + owner_moves(merges, histories) + owner_merges(merges, histories),
      merges
    )
  end

  defp owner_moves(merges, histories),
    do: merges |> Enum.map(&history(histories, &1.card).owner_moves) |> Enum.sum()

  defp owner_merges(merges, histories),
    do: Enum.count(merges, &history(histories, &1.card).owner_merged?)

  defp history(histories, card),
    do: Map.get(histories, card, %{owner_moves: 0, owner_merged?: false})

  defp measure(name, value, goal, target \\ nil),
    do: %{name: name, value: value, goal: goal, target: target}

  defp lead_time([]), do: :not_measured

  defp lead_time(merges) do
    times = for merge <- merges, do: {DateTime.diff(merge.merged_at, merge.build_at), merge.card}
    {slowest, card} = Enum.max(times)

    %{
      median: median(for {seconds, _card} <- times, do: seconds),
      slowest: %{card: card, seconds: slowest}
    }
  end

  defp deploy_frequency(merges, %{from: from, to: to}) do
    # A day at a summer-time switch lasts 23 or 25 hours: it counts as one day.
    days = max(round(DateTime.diff(to, from) / 86_400), 1)
    ratio(Enum.count(merges, &(not &1.deploy_failed)), days)
  end

  defp failure_rate([], _later), do: :not_measured

  defp failure_rate(merges, later),
    do: ratio(Enum.count(merges, &failed?(&1, later)), length(merges))

  # A merge failed when its Deploy failed, or when a later merge reverts or fixes its Card.
  defp failed?(%{deploy_failed: true}, _later), do: true

  defp failed?(merge, later) do
    names = ~r/#{Regex.escape(merge.card)}(?!\d)/

    Enum.any?(later, fn other ->
      DateTime.compare(other.merged_at, merge.merged_at) == :gt and is_binary(other.title) and
        Regex.match?(~r/\A\s*(revert|fix)/i, other.title) and Regex.match?(names, other.title)
    end)
  end

  defp time_to_restore([]), do: :not_measured

  defp time_to_restore(stops) do
    times = for stop <- stops, do: DateTime.diff(stop.ended_at, stop.began_at)
    %{median: median(times), longest: Enum.max(times)}
  end

  defp tokens(merges, tokens) do
    counted = for merge <- merges, Map.has_key?(tokens, merge.card), uniq: true, do: merge.card

    case counted do
      [] -> :not_measured
      cards -> ratio(Enum.sum(for card <- cards, do: tokens[card]), length(cards))
    end
  end

  defp per_card(:not_measured, _merges), do: :not_measured
  defp per_card(_count, []), do: :not_measured
  defp per_card(count, merges), do: ratio(count, length(merges))

  defp ratio(count, of), do: Float.round(count / of, 2)

  # The median of `values`: the middle one, or the mean of the two middle ones, rounded down.
  defp median(values) do
    sorted = Enum.sort(values)
    middle = div(length(sorted), 2)

    if rem(length(sorted), 2) == 1,
      do: Enum.at(sorted, middle),
      else: div(Enum.at(sorted, middle - 1) + Enum.at(sorted, middle), 2)
  end
end
