defmodule Conductor.Core.RefactorList do
  @moduledoc """
  The TechLead's weekly refactor list, as pure functions (conductor#210; guides/architecture/validation-and-review.md,
  section 5). The code review gives each pull request a Score from 1 to 10 with its reason, and the Score gates
  nothing. Once a week, Conductor ranks every Score row of the week: the lowest Score first, with its reason and the
  files of its pull request. The TechLead reads the list through the refactor list Query and proposes refactor Cards
  from it.

  A week is an ISO week in UTC, from Monday 00:00, named as `2026-W49`. The StateKeeper records each Score row at the
  time of the `Clock` Fact that first follows it, and at the first `Clock` Fact of a week it saves the list of the
  week before, once: the week is the list's fingerprint.
  """

  # The most rows that one list holds: the lowest Scores only.
  @max_items 10

  @typedoc "One recorded Score row: the Card, the commit, the round, the Score, its reason and the files of the pull request."
  @type row :: %{
          card: String.t(),
          commit: String.t(),
          round: pos_integer(),
          score: 1..10,
          reason: String.t(),
          files: [String.t()]
        }

  @doc """
  The week whose list the first `Clock` Fact of the week of `now` saves: the week before, with its start and its end.

      iex> Conductor.Core.RefactorList.last_week(~U[2026-12-07 15:00:00Z])
      %{week: "2026-W49", from: ~U[2026-11-30 00:00:00Z], to: ~U[2026-12-07 00:00:00Z]}
      iex> Conductor.Core.RefactorList.last_week(~U[2027-01-04 00:00:00Z]).week
      "2026-W53"
  """
  @spec last_week(DateTime.t()) :: %{week: String.t(), from: DateTime.t(), to: DateTime.t()}
  def last_week(now) do
    to = week_start(now)
    from = DateTime.add(to, -7, :day)
    %{week: week(from), from: from, to: to}
  end

  @doc """
  The list of the Score rows `rows` of one week: the lowest Score first, and for one Score by Card and round;
  at most #{@max_items} rows. An empty week gives an empty list.

      iex> rows = for {card, score} <- [{"c#1", 9}, {"c#2", 5}, {"c#3", 7}],
      ...>   do: %{card: card, commit: "a", round: 1, score: score, reason: "r", files: []}
      iex> rows |> Conductor.Core.RefactorList.rank() |> Enum.map(& &1.score)
      [5, 7, 9]
      iex> Conductor.Core.RefactorList.rank([])
      []
  """
  @spec rank([row()]) :: [row()]
  def rank(rows) do
    rows
    |> Enum.sort_by(&{&1.score, &1.card, &1.round})
    |> Enum.take(@max_items)
  end

  # The name of the ISO week of `time`, such as `2026-W49`.
  defp week(time) do
    {year, number} = time |> DateTime.to_date() |> Date.to_erl() |> :calendar.iso_week_number()
    "#{year}-W#{String.pad_leading(Integer.to_string(number), 2, "0")}"
  end

  # The start of the week of `time`: its Monday at 00:00 UTC.
  defp week_start(time),
    do:
      time
      |> DateTime.to_date()
      |> Date.beginning_of_week()
      |> DateTime.new!(~T[00:00:00], "Etc/UTC")
end
