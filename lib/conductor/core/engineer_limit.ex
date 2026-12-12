defmodule Conductor.Core.EngineerLimit do
  @moduledoc """
  The runtime Settings of the Engineers, as pure functions (conductor#203; guides/architecture/card-lifecycle.md,
  "Which Card gets an Engineer", and guides/architecture/ui-and-operations.md, section 3): the Engineer limit, and the
  share of the workstation that each Engineer takes (conductor#456; guides/architecture/capacity.md, "The Engineers
  share the cores"). The Owner saves each Setting through the API, and each reader reads the saved value at its next
  pass.

  | Setting | What it sets | Start value |
  |---|---|---|
  | `max_running_cards` | The Engineer limit: the most Engineers that run at one time. | 6 |
  | `max_engineers` | The maximum: the limit never goes above it. | 6 |
  | `rate_up_below` | Under this change failure rate, in percent, the limit goes up by one. | 10 |
  | `rate_down_above` | Over this change failure rate, in percent, the limit goes down by one. | 25 |
  | `schedulers_per_engineer` | The BEAM schedulers of each Elixir run of an Engineer. | 4 |
  | `heavy_runs_at_once` | The most heavy runs of all Engineers at one time: `mix precommit`, `make baselines`, the browser tests. | 3 |

  Conductor uses the start value of a Setting until the Owner saves another. The Owner chose the start value 6 of the
  limit on 2026-12-07; the thresholds are the proposal of card 203 (2026-12-04), and the share is the proposal of card
  456 (2026-12-12): six Engineers and the CI runner on the 14 threads of the workstation.

  **The limit follows the change failure rate.** `follow/3` reads the change failure rate of the newest saved week
  (`Conductor.Core.Measures`), the last 7 days. Over `rate_down_above` the limit goes down by one, and under
  `rate_up_below` it goes up by one. The limit never goes below 1 and never above `max_engineers`. It moves once for
  each week: the StateKeeper saves the week in which it moved, so a later pass of the same week moves it no more, also
  after the Owner sets it back by hand.
  """

  @start %{
    "max_running_cards" => 6,
    "max_engineers" => 6,
    "rate_up_below" => 10,
    "rate_down_above" => 25,
    "schedulers_per_engineer" => 4,
    "heavy_runs_at_once" => 3
  }

  @typedoc "The value of each Setting, by its name."
  @type settings :: %{String.t() => integer()}

  @typedoc "The change failure rate of one week: its period, and the share of failed merges (nil for no data)."
  @type rate :: %{period: String.t() | nil, rate: float() | nil}

  @doc "The name of each Setting that the Owner saves, in the order of the table above."
  @spec names() :: [String.t()]
  def names,
    do: [
      "max_running_cards",
      "max_engineers",
      "rate_up_below",
      "rate_down_above",
      "schedulers_per_engineer",
      "heavy_runs_at_once"
    ]

  @doc """
  The Settings of `saved`, the saved text of each Setting by its name: the start value of each Setting that the Owner
  never saved, and each saved value as a number.

      iex> Conductor.Core.EngineerLimit.settings(%{"max_running_cards" => "2"})["max_running_cards"]
      2
  """
  @spec settings(%{String.t() => String.t()}) :: settings()
  def settings(saved) do
    for {name, start} <- @start, into: %{} do
      case Integer.parse(Map.get(saved, name, "")) do
        {value, ""} -> {name, value}
        _none -> {name, start}
      end
    end
  end

  @doc """
  The new Settings when the Owner changes `changes` of `settings`: `{:ok, settings}`, or `{:error, reasons}`, one
  reason for each Setting that may not take its value. Each value is a whole number; the limit is from 1 to the
  maximum; the maximum is from 1 to 20; each threshold is from 0 to 100, and the low one is under the high one; the
  schedulers of an Engineer are from 1 to 64, and the heavy runs at once from 1 to 20.

      iex> start = Conductor.Core.EngineerLimit.settings(%{})
      iex> Conductor.Core.EngineerLimit.check(start, %{"max_running_cards" => 9})
      {:error, %{"max_running_cards" => "The limit is a whole number from 1 to the maximum, 6."}}
  """
  @spec check(settings(), map()) :: {:ok, settings()} | {:error, %{String.t() => String.t()}}
  def check(settings, changes) do
    unknown = for {name, _value} <- changes, not Map.has_key?(@start, name), do: name
    merged = Map.merge(settings, Map.take(changes, names()))

    reasons =
      Map.new(
        unknown,
        &{&1, "No Setting has this name; the Settings are #{Enum.join(names(), ", ")}."}
      )
      |> Map.merge(reasons(merged))

    if reasons == %{}, do: {:ok, merged}, else: {:error, reasons}
  end

  defp reasons(merged) do
    max = merged["max_engineers"]

    [
      {"max_engineers", whole?(max, 1, 20), "The maximum is a whole number from 1 to 20."},
      {"max_running_cards", whole?(merged["max_running_cards"], 1, max),
       "The limit is a whole number from 1 to the maximum, #{max}."},
      {"rate_up_below", whole?(merged["rate_up_below"], 0, 100),
       "The threshold is a whole number from 0 to 100."},
      {"rate_down_above",
       whole?(merged["rate_down_above"], 0, 100) and
         merged["rate_up_below"] < merged["rate_down_above"],
       "The threshold is a whole number from 0 to 100, above the low threshold."},
      {"schedulers_per_engineer", whole?(merged["schedulers_per_engineer"], 1, 64),
       "The schedulers of an Engineer are a whole number from 1 to 64."},
      {"heavy_runs_at_once", whole?(merged["heavy_runs_at_once"], 1, 20),
       "The heavy runs at once are a whole number from 1 to 20."}
    ]
    |> Enum.reject(fn {_name, valid?, _reason} -> valid? end)
    |> Map.new(fn {name, _valid?, reason} -> {name, reason} end)
  end

  defp whole?(value, from, to), do: is_integer(value) and is_integer(to) and value in from..to//1

  @doc """
  The move of the limit of `settings` for `rate`, the change failure rate of the newest week, when the limit last
  moved in the week `moved_in`: `:stay`, or `{:move, limit, sentence}` with the new limit and the sentence that tells
  the Owner why.

      iex> start = Conductor.Core.EngineerLimit.settings(%{})
      iex> Conductor.Core.EngineerLimit.follow(start, nil, %{period: "2026-W49", rate: 0.4})
      {:move, 5, "Conductor lowered the limit from 6 to 5: the change failure rate of 2026-W49 was 40%."}
  """
  @spec follow(settings(), String.t() | nil, rate()) :: :stay | {:move, pos_integer(), String.t()}
  def follow(_settings, _moved_in, %{rate: rate}) when not is_number(rate), do: :stay
  def follow(_settings, period, %{period: period}), do: :stay

  def follow(settings, _moved_in, %{period: period, rate: rate}) do
    limit = settings["max_running_cards"]
    percent = percent(rate)

    to =
      case side(settings, rate) do
        :over -> max(limit - 1, 1)
        :under -> min(limit + 1, settings["max_engineers"])
        :between -> limit
      end

    if to == limit,
      do: :stay,
      else:
        {:move, to,
         "Conductor #{if to < limit, do: "lowered", else: "raised"} the limit from #{limit} to #{to}: " <>
           "the change failure rate of #{period} was #{percent}%."}
  end

  @doc """
  Where the change failure rate `rate`, a share, stands against the thresholds of `settings`: `:over` the high one,
  `:under` the low one, or `:between` them. `follow/3` moves the limit by it, and the Controls page names it.

      iex> Conductor.Core.EngineerLimit.side(Conductor.Core.EngineerLimit.settings(%{}), 0.4)
      :over
  """
  @spec side(settings(), number()) :: :over | :under | :between
  def side(settings, rate) do
    cond do
      percent(rate) > settings["rate_down_above"] -> :over
      percent(rate) < settings["rate_up_below"] -> :under
      true -> :between
    end
  end

  @doc "The share `rate` in whole percent, as the Settings and the Owner state the thresholds."
  @spec percent(number()) :: integer()
  def percent(rate), do: round(rate * 100)
end
