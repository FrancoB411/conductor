defmodule Conductor.Runtime.StateKeeper.ScoreRecorderTest do
  @moduledoc """
  The ScoreRecorder records the waiting Score rows at a `Clock` Fact, with the files of each Card's pull request, and
  keeps them waiting when a write fails (conductor#210). A SQLite trigger that refuses each new row stands in for a
  busy database.
  """

  use Conductor.DataCase, async: true

  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Runtime.StateKeeper.ScoreRecorder
  alias Conductor.Runtime.Storage.ReviewScore

  @now ~U[2026-12-03 15:00:00Z]

  defp waiting(card),
    do:
      ScoreRecorder.keep(ScoreRecorder.new(), %{
        card: card,
        scores: [%{commit: "a", round: 1, score: 4, reason: "Why 4."}]
      })

  test "a Card with no pull request records its Score rows with no files" do
    assert ScoreRecorder.update(waiting("c#1"), @now, %{}) == ScoreRecorder.new()

    assert [%ReviewScore{card: "c#1", score: 4, files: []}] = Repo.all(ReviewScore)
  end

  test "a refused write keeps the Score rows waiting for the next Clock Fact" do
    Repo.query!("""
    CREATE TRIGGER review_scores_busy BEFORE INSERT ON review_scores
    BEGIN SELECT RAISE(ABORT, 'database is busy'); END
    """)

    cards = %{"c#1" => %{facts: %{pull_request: %{files: ["lib/x.ex"]}}}}
    waiting = waiting("c#1")

    log = capture_log(fn -> assert ScoreRecorder.update(waiting, @now, cards) == waiting end)

    assert log =~ "The StateKeeper could not record the Score rows: database is busy"

    Repo.query!("DROP TRIGGER review_scores_busy")

    assert ScoreRecorder.update(waiting, DateTime.add(@now, 60), cards) == ScoreRecorder.new()
    assert [%ReviewScore{files: ["lib/x.ex"]}] = Repo.all(ReviewScore)
  end
end
