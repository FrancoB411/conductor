defmodule Conductor.Core.CILog do
  @moduledoc """
  The answer of the tool `ci_log`, as a pure function (conductor#341): why CI failed on the newest commit of a Card's
  pull request, from the log of each failed job. A test log is about 4 MB, so the answer holds only the lines that
  explain the failure, for each job:

  - `result`: each test result line, such as `1312 tests, 2 failures`;
  - `failures`: each failure block, such as an ExUnit `1) test ...` block or an `** (Mix)` error with its indented
    lines, at most 20 of them, and `left_out` counts the others;
  - `last_lines`: the last 50 lines of the log.

  It drops the time that the Gitea runner writes at the start of each line, each terminal colour code, and the end of
  each line past 400 characters. The answer, as the JSON text that the tool answers, is 40,000 characters or
  less. When it is longer, each job gets a share of the bound, and a job smaller than its share gives the rest to the
  larger jobs. A job keeps, in this order: each result line, failure blocks for up to half of its share, its last
  lines from the end, then more failure blocks. `left_out` counts each block left out. When the jobs are too many for
  each to keep 600 characters, the answer leaves out the jobs at the end, and the summary names them.
  """

  @typedoc "The log of one failed CI job, as the GitHost reads it: the name of its check and its text."
  @type job_log :: %{name: String.t(), log: String.t()}

  @typedoc "The lines of one failed job that explain the failure."
  @type excerpt :: %{
          name: String.t(),
          result: [String.t()],
          failures: [String.t()],
          left_out: non_neg_integer(),
          last_lines: String.t()
        }

  @typedoc "The answer of the tool: the Card, its newest commit, the CI result, a summary and each failed job."
  @type answer :: %{
          card: String.t(),
          commit: String.t() | nil,
          ci: String.t() | nil,
          summary: String.t(),
          jobs: [excerpt()]
        }

  # The most characters of the JSON text of an answer: the rule "A tool answer stays bounded" of conductor#341.
  @bound 40_000
  @last 50
  @blocks 20
  @block_lines 40
  @line_chars 400
  # The least characters that a job keeps in a bounded answer: its name and its result line.
  @least 600

  # The start of the line of a failed job's log that names an Owner step (conductor#674).
  @owner_step "OWNER STEP:"

  @stamp ~r/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z ?/
  @colour ~r/\e\[[0-9;?]*[A-Za-z]/
  @result ~r/\b\d+ (?:tests?|doctests?|propert(?:y|ies)|features?|scenarios?)\b.*\b\d+ failures?\b/
  @block_start ~r/\A(\s{0,4})(?:\d+\) \S|\*\* \(|error:)/

  @doc """
  The answer for `card` whose newest commit is `commit`, with the CI result `ci` and the logs `logs` of its failed
  jobs, bounded to 40,000 characters of JSON text. A Card with no commit has no pull request.
  """
  @spec answer(String.t(), String.t() | nil, String.t() | nil, [job_log()]) :: answer()
  def answer(card, nil, _ci, _logs),
    do: %{
      card: card,
      commit: nil,
      ci: nil,
      summary: "The Card has no pull request, so CI has no result.",
      jobs: []
    }

  def answer(card, commit, ci, logs) do
    jobs = if ci in ~w(failure error), do: Enum.map(logs, &excerpt/1), else: []
    fit(%{card: card, commit: commit, ci: ci, summary: summary(commit, ci, jobs), jobs: jobs})
  end

  @doc """
  The Owner step that the log `log` of a failed job names (conductor#674): its first line that starts with
  `OWNER STEP:`, with no time stamp and no colour code, or nil when the log has none. Such a job waits on the Owner,
  not on the Engineer. The marker is generic: any repo prints it, and Conductor holds no rule of any repo.

      iex> Conductor.Core.CILog.owner_step("2026-12-21T07:01:01Z OWNER STEP: make review-writes PR=954\nexit 1")
      "OWNER STEP: make review-writes PR=954"
      iex> Conductor.Core.CILog.owner_step("1 test, 1 failure")
      nil
  """
  @spec owner_step(String.t()) :: String.t() | nil
  def owner_step(log) do
    # A test log is about 4 MB: only a log with the marker is split into lines.
    if String.contains?(log, @owner_step),
      do:
        log
        |> String.split("\n")
        |> Enum.map(&clean/1)
        |> Enum.find(&String.starts_with?(&1, @owner_step))
  end

  @doc """
  The Owner steps of the failed jobs `jobs` of a commit, one line each, when every failed job names one (conductor#674);
  nil when a job names none, or when no failed job is known. Then the commit waits on the Owner only.

      iex> Conductor.Core.CILog.owner_steps([%{name: "PR rules", owner_step: "OWNER STEP: make review-writes"}])
      "OWNER STEP: make review-writes"
      iex> Conductor.Core.CILog.owner_steps([%{name: "a", owner_step: "OWNER STEP: x"}, %{name: "b", owner_step: nil}])
      nil
      iex> Conductor.Core.CILog.owner_steps([])
      nil
  """
  @spec owner_steps([%{name: String.t(), owner_step: String.t() | nil}] | nil) :: String.t() | nil
  def owner_steps([_job | _] = jobs) do
    if Enum.all?(jobs, &is_binary(&1.owner_step)),
      do: jobs |> Enum.map(& &1.owner_step) |> Enum.uniq() |> Enum.join("\n")
  end

  def owner_steps(_jobs), do: nil

  # The lines of the log of `job` that explain the failure.
  defp excerpt(%{name: name, log: log}) do
    lines = log |> String.split("\n") |> Enum.map(&clean/1) |> drop_trailing_blanks()
    blocks = blocks(lines, [])

    %{
      name: name,
      result: Enum.filter(lines, &Regex.match?(@result, &1)),
      failures: Enum.take(blocks, @blocks),
      left_out: max(length(blocks) - @blocks, 0),
      last_lines: lines |> Enum.take(-@last) |> Enum.join("\n")
    }
  end

  defp summary(commit, ci, jobs) when ci in ~w(failure error),
    do:
      "CI failed on commit #{commit}. The failed jobs: " <>
        if(jobs == [],
          do: "none that Conductor can read.",
          else: Enum.map_join(jobs, ", ", & &1.name) <> "."
        )

  defp summary(commit, "success", _jobs), do: "CI passed on commit #{commit}."
  defp summary(commit, _ci, _jobs), do: "CI has not ended on commit #{commit}."

  defp clean(line) do
    line =
      line |> String.replace(@stamp, "") |> String.replace(@colour, "") |> String.trim_trailing()

    if String.length(line) > @line_chars,
      do: String.slice(line, 0, @line_chars) <> " [cut]",
      else: line
  end

  defp drop_trailing_blanks(lines),
    do: lines |> Enum.reverse() |> Enum.drop_while(&(&1 == "")) |> Enum.reverse()

  # Each failure block: a start line, then each line that is blank or indented more than the start line.
  defp blocks([], found), do: Enum.reverse(found)

  defp blocks([line | rest], found) do
    case Regex.run(@block_start, line) do
      [_match, indent] ->
        {body, rest} = Enum.split_while(rest, &inside?(&1, String.length(indent)))
        block = [line | drop_trailing_blanks(body)] |> Enum.take(@block_lines) |> Enum.join("\n")
        blocks(rest, [block | found])

      nil ->
        blocks(rest, found)
    end
  end

  defp inside?("", _indent), do: true
  defp inside?(line, indent), do: indent(line) > indent

  defp indent(line), do: String.length(line) - String.length(String.trim_leading(line))

  # The answer as it is when it fits the bound; else each job gets its share of the bound (`share/1`).
  defp fit(answer), do: if(size(answer) <= @bound, do: answer, else: share(answer))

  # Keeps the most jobs that each get at least @least characters, and leaves the others out, by name in the summary.
  # Then each job gets its share of the room: a job smaller than its share keeps all it holds, and gives the rest of its
  # share to the larger jobs. A last check leaves out the last job when the count of the sizes missed.
  defp share(%{jobs: jobs} = answer) do
    count = kept_count(answer)
    {kept, gone} = Enum.split(jobs, count)

    shared = %{
      answer
      | summary: answer.summary <> left_out(gone),
        jobs: trim_all(kept, room(answer, jobs, count))
    }

    if size(shared) <= @bound or kept == [], do: shared, else: share(drop_last(answer))
  end

  # The most jobs of the answer that each get at least @least characters of the room.
  defp kept_count(%{jobs: jobs} = answer),
    do: Enum.find(length(jobs)..0//-1, 0, &(room(answer, jobs, &1) >= &1 * @least))

  defp trim_all(jobs, room),
    do: Enum.zip_with(jobs, shares(Enum.map(jobs, &size/1), room), &trim/2)

  defp drop_last(%{jobs: jobs} = answer),
    do: %{
      answer
      | jobs: Enum.drop(jobs, -1),
        summary: answer.summary <> left_out([List.last(jobs)])
    }

  # The characters left for `count` jobs of `jobs`, with each of the others named in the summary, and a comma between
  # two jobs.
  defp room(answer, jobs, count) do
    gone = Enum.drop(jobs, count)
    @bound - size(%{answer | jobs: [], summary: answer.summary <> left_out(gone)}) - count
  end

  defp left_out([]), do: ""
  defp left_out(gone), do: " Left out for size: " <> Enum.map_join(gone, ", ", & &1.name) <> "."

  # The share of each job of the sizes `sizes` in `room`, smallest first, in the order of `sizes`.
  defp shares(sizes, room) do
    {given, _room, _left} =
      sizes
      |> Enum.with_index()
      |> Enum.sort()
      |> Enum.reduce({%{}, room, length(sizes)}, fn {size, index}, {given, room, left} ->
        give = min(size, div(room, left))
        {Map.put(given, index, give), room - give, left - 1}
      end)

    for index <- Enum.to_list(0..(length(sizes) - 1)//1), do: given[index]
  end

  # The parts of `job` that fit `share` characters, in their order of value: each result line, the failure blocks for
  # up to half of the room, the last lines from the end, then more failure blocks. `left_out` counts each block left
  # out.
  defp trim(job, share), do: if(size(job) <= share, do: job, else: cut(job, share))

  defp cut(job, share) do
    empty = %{
      job
      | result: [],
        failures: [],
        left_out: job.left_out + length(job.failures),
        last_lines: ""
    }

    {result, room} = take(job.result, share - size(empty), 3)
    {failures, last_lines} = parts(job, room)

    %{
      empty
      | result: result,
        failures: failures,
        left_out: empty.left_out - length(failures),
        last_lines: last_lines
    }
  end

  # The failure blocks and the last lines of `job` that fit `room`: blocks for up to half of it, the last lines from
  # the end, then more blocks.
  defp parts(job, room) do
    half = div(room, 2)
    {first, half_left} = take(job.failures, half, 3)
    lines = job.last_lines |> String.split("\n") |> Enum.reverse()
    {last, room} = take(lines, room - half + half_left, 2)
    {more, _room} = take(Enum.drop(job.failures, length(first)), room, 3)
    {first ++ more, last |> Enum.reverse() |> Enum.join("\n")}
  end

  # The first texts of `texts` that fit `room` characters of JSON text, and the room left. Each text costs its escaped
  # characters and `extra`: 3 for an item of a list (its quotes and a comma), 2 for a line of a text (its escaped new
  # line).
  defp take(texts, room, extra) do
    Enum.reduce_while(texts, {[], room}, fn text, {taken, room} ->
      cost = size(text) - 2 + extra

      if cost <= room,
        do: {:cont, {[text | taken], room - cost}},
        else: {:halt, {taken, room}}
    end)
    |> then(fn {taken, room} -> {Enum.reverse(taken), room} end)
  end

  # The characters of the JSON text of `value`.
  defp size(value), do: String.length(Jason.encode!(value))
end
