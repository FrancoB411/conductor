defmodule Conductor.Features.Conductor537Test do
  # dendral/conductor#537: the merge budget reads each green and merge time from Gitea, and Conductor keeps no copy of
  # them. Before it, the `merge_times` table held the time of the Clock Fact that first saw each change. So a slow
  # Sensor or a Conductor that was down moved the times. The steps drive the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex). They drive the real Measures and GitHost Sensors and the Clock at
  # fixed times. They restart the StateKeeper as a deploy restarts Conductor.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-537.feature"

  import Conductor.MergeBudgetSteps, only: [merge_not_run: 1, restart: 0]
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.CardText

  # Sat 2026-12-19, in UTC.
  @day ~U[2026-12-19 00:00:00Z]

  # Each merge of the history waits 15 minutes from its green CI, so the merge budget is 15 minutes.
  @wait 15 * 60

  # The merge budget before 20 merges exist (`Conductor.Core.Stops.merge_budget/1`).
  @default_budget 600

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  # Scenario: A late read keeps the true merge time

  defgiven ~r/^Gitea merged a pull request at 10:00, and Conductor was down until 10:20\z/,
           _,
           _ do
    # 19 merges of the day before, one each hour, and the merge at 10:00: each 15 minutes after its green CI.
    for hour <- 0..18, do: merged(DateTime.add(at(hour, 0), -86_400))
    merged(at(10, 0))

    # Conductor starts at 10:20: its first Clock Fact, then the first read of the Measures Sensor.
    restart()
    MeasuresPass.run(at(10, 20))
    :ok
  end

  defwhen ~r/^the StateKeeper computes the merge budget\z/, _, _ do
    # A Card in Review turns green at 10:30, and the Clock runs past each budget.
    card = in_review(at(10, 30))
    StopsPass.run(at(10, 31))
    StopsPass.run(DateTime.add(at(10, 30), @default_budget + 60))
    assert merge_not_run(card) == []
    StopsPass.run(DateTime.add(at(10, 30), @wait + 60))
    {:ok, %{card: card}}
  end

  defthen ~r/^the merge budget counts that merge with its merge time of 10:00\z/,
          _,
          %{card: card} do
    # The budget is 15 minutes: the merge of 10:00 waited 15 minutes from its green CI. Read at 10:20 instead, it
    # would wait 35 minutes, and the 90th percentile would be 35 minutes.
    assert [%Stop{began_at: began}] = merge_not_run(card)
    assert began == DateTime.add(at(10, 30), @wait)

    # A restart forgets no budget: before the next read of the Measures Sensor, the budget is unknown, so no Card gets
    # the 10 minutes of no merges. The open Stop stays open.
    restart()
    other = in_review(at(11, 0))
    StopsPass.run(DateTime.add(at(11, 0), @default_budget + 60))
    assert merge_not_run(other) == []
    assert [%Stop{began_at: ^began, ended_at: nil}] = merge_not_run(card)

    # The next read of the Measures Sensor gives the same budget: Gitea holds each time.
    MeasuresPass.run(DateTime.add(at(11, 0), @default_budget + 90))
    StopsPass.run(DateTime.add(at(11, 0), @wait + 60))
    assert [%Stop{began_at: other_began}] = merge_not_run(other)
    assert other_began == DateTime.add(at(11, 0), @wait)
    :ok
  end

  # Scenario: A late read keeps the true green time

  defgiven ~r/^CI turned green on a Card in Review at 09:00, and the GitHost Sensor first read it at 09:05\z/,
           _,
           _ do
    # Conductor runs since 08:50, and the Measures Sensor reads no merges: the budget is 10 minutes.
    MeasuresPass.run(at(8, 50))
    card = in_review(at(9, 0), read_at: at(9, 5))
    {:ok, %{card: card}}
  end

  defwhen ~r/^the StateKeeper gives the Stops of the Card\z/, _, _ do
    StopsPass.run(DateTime.add(at(9, 0), @default_budget + 1))
    :ok
  end

  defthen ~r/^the Card's wait to merge counts from 09:00\z/, _, %{card: card} do
    # The merge budget runs from Gitea's green time, 09:00, not from the read at 09:05.
    assert [%Stop{began_at: began}] = merge_not_run(card)
    assert began == DateTime.add(at(9, 0), @default_budget)
    :ok
  end

  # Scenario: No code reads or writes the table

  defgiven ~r/^the merge of this Card\z/, _, _ do
    {:ok, %{sources: for(file <- Path.wildcard("lib/**/*.ex"), do: {file, File.read!(file)})}}
  end

  defwhen ~r/^a reader searches lib\/ for merge_times\z/, _, %{sources: sources} do
    {:ok, %{found: for({file, source} <- sources, source =~ "merge_times", do: {file, source})}}
  end

  defthen ~r/^the reader finds no line that names the table, since card conductor#615 drops it\z/,
          _,
          %{sources: sources, found: found} do
    # conductor#615 deleted the shortcut tag that named the table, with the migration that drops it. No module names
    # the old helpers either.
    assert found == []
    assert for({file, text} <- sources, text =~ ~r/\bMerge(Table|Time)\b/, do: file) == []
    :ok
  end

  defp merged(merged_at), do: Twin.merged_after_green(merged_at, @wait)

  # A Card in Review passed the code review of its newest commit, in Build (conductor#630): the marker of a passed
  # review, as Conductor writes it on the Card (conductor#165).
  @passed "A saved review.\n\n<!-- code-review commit=c0ffee1 inputs=v1:x round=1 blocking= verdict=pass -->"

  # A Card in Review whose CI turned green at `green_at`. The GitHost Sensor reads it at `read_at` (default `green_at`).
  defp in_review(green_at, options \\ []) do
    card = Twin.green_in_review(CardText.valid(), green_at)
    :ok = Gitea.add_comment(card, MarkerSignature.sign(card, @passed))
    :ok = Sensors.GitHost.read(card)
    :ok = BoardActions.read_column(card)
    CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    StopsPass.run(Keyword.get(options, :read_at, green_at))
    card
  end

  defp at(hour, minute), do: DateTime.add(@day, hour * 3600 + minute * 60)
end
