defmodule ConductorWeb.CardsPerDay do
  @moduledoc """
  The tile "Cards done per day" of the Progress page (conductor#733), in the words and numbers of the `measure` part of
  `ConductorWeb.ScreenComponents`: the Cards that Gitea merged on each of the last 30 days, today at the right.

  The full days come from `Queries.Performance.cards_per_day/1`. The count of today is the count of "Merged today"
  (`ConductorWeb.ProgressMeasures.merged_today/1`), so the page shows one number for today. While that count is
  unread, the tile loads, as each other tile does.

    * **The line** has a gap at a day with no saved measures, and stands at zero on a day with no merged Card. The line
      to today is dashed, because today is not over.
    * **The axis** names one date for each week back from today.
    * **The normal range** goes from the 10th to the 90th percentile of the full days, so about 8 of 10 days are in it.
      With fewer than 7 saved days there is no range. The Owner set no goal for a day, so no day is off goal.
    * **The note** compares the mean of the last 7 full days with that of the 7 days before, and names the best day. A
      day with no saved measures counts in no mean.
  """

  @week 7

  @doc """
  The tile, from `days`, the full days with their counts, the oldest first, and `today`, the count of today, or
  `:loading`. It gives the assigns of `ConductorWeb.ScreenComponents.measure/1`.
  """
  @spec of([%{day: Date.t(), cards: non_neg_integer() | nil}], non_neg_integer() | :loading) ::
          map()
  def of(days, today) do
    counts = Enum.map(days, & &1.cards)
    count = if today != :loading, do: today
    values = counts ++ [count]
    band = band(Enum.reject(counts, &is_nil/1))

    %{
      id: "measure-cards_per_day",
      tile: 0,
      label: "Cards done per day",
      value: count && Integer.to_string(count),
      unit: "today",
      loading: today == :loading,
      detail: detail(days, count),
      values: values,
      labels: labels(days),
      end_label: "today",
      span: "each of the last 30 days",
      open_end: true,
      states: Enum.map(values, &if(&1, do: :success, else: :idle)),
      band: band,
      state: if(count, do: :success, else: :idle),
      info: info(values, count, band)
    }
  end

  # The date of each week back from today, and nil for each other day and for today.
  defp labels(days) do
    n = length(days)

    for({%{day: day}, i} <- Enum.with_index(days), do: if(rem(n - i, @week) == 0, do: date(day))) ++
      [nil]
  end

  defp band(counts) when length(counts) < @week, do: nil

  defp band(counts) do
    sorted = Enum.sort(counts)
    last = length(sorted) - 1
    {Enum.at(sorted, round(last * 0.1)), Enum.at(sorted, round(last * 0.9))}
  end

  defp detail(_days, nil), do: ""

  defp detail(days, today) do
    newest = Enum.reverse(days)

    parts = [
      mean(Enum.take(newest, @week), "in the last 7 days"),
      mean(newest |> Enum.drop(@week) |> Enum.take(@week), "in the 7 days before"),
      best(newest, today)
    ]

    case Enum.reject(parts, &is_nil/1) do
      [] -> "no Card done yet"
      parts -> Enum.join(parts, " · ")
    end
  end

  defp mean(days, words) do
    case for(%{cards: cards} when cards != nil <- days, do: cards) do
      [] -> nil
      counts -> "#{decimal(Enum.sum(counts) / length(counts))} a day #{words}"
    end
  end

  # The best of the 30 days, the newest one of equal days; none when no day has a Card.
  defp best(newest, today) do
    days = [
      {today, "today"} | for(%{cards: n, day: day} when n != nil <- newest, do: {n, date(day)})
    ]

    case Enum.max_by(days, &elem(&1, 0)) do
      {0, _day} -> nil
      {count, day} -> "best day #{day}: #{count}"
    end
  end

  defp info(values, count, band),
    do: %{
      counts:
        "How many Cards Gitea merged on each day, from midnight to midnight on your clock. Today is not over, so " <>
          "the line to it is dashed. A gap is a day that Conductor did not save.",
      scale: scale(values),
      goal: nil,
      far: nil,
      rising: true,
      band: band,
      band_label: band && "#{elem(band, 0)} to #{elem(band, 1)}",
      now: count && {count, Integer.to_string(count)},
      red: [],
      caveat: nil,
      next: {"Cards merged per hour", "#measure-cards_merged"}
    }

  # The end of the scale of the info pop-up: the next ten at or above the best day.
  defp scale(values) do
    best = values |> Enum.reject(&is_nil/1) |> Enum.max(fn -> 0 end)
    scale = max(ceil(best / 10), 1) * 10
    {scale, Integer.to_string(scale)}
  end

  defp date(day), do: Calendar.strftime(day, "%b %-d")

  # A mean with one decimal at most.
  defp decimal(mean) do
    rounded = Float.round(mean, 1)
    if rounded == trunc(rounded), do: "#{trunc(rounded)}", else: "#{rounded}"
  end
end
