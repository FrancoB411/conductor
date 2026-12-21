defmodule Conductor.Core.CommandResultsTest do
  # conductor#491: what a finished Command of Conductor changed on its Card, as the StateKeeper reads it from the run
  # that ObanUniqueJob logs.
  use ExUnit.Case, async: true

  alias Conductor.Core.CommandResults
  alias Conductor.Core.Facts.Column

  doctest Conductor.Core.CommandResults

  defp run(command, result, args \\ %{}),
    do: %{card: "conductor#1", command: command, result: result, args: args}

  defp column(column), do: %Column{card: "conductor#1", column: column}

  test "a merge that is done is the merge of its head" do
    assert CommandResults.of(run("merge_pull_request", "done", %{"head" => "c0ffee1"})) == [
             {:merged, "c0ffee1"}
           ]

    # Zero: an update of a branch behind master merged nothing, and a failed merge changes nothing.
    assert CommandResults.of(
             run("merge_pull_request", "done: :branch_updated", %{"head" => "c0ffee1"})
           ) == []

    assert CommandResults.of(
             run("merge_pull_request", "failed: :timeout", %{"head" => "c0ffee1"})
           ) == []
  end

  test "a move, a move into Build and a put in Draft that are done give the Card's column" do
    assert CommandResults.of(run("move_card", "done", %{"column" => "Done"})) == [column("Done")]
    assert CommandResults.of(run("move_into_build", "done")) == [column("Build")]
    assert CommandResults.of(run("put_in_draft", "done")) == [column("Draft")]
    assert CommandResults.of(run("put_in_draft", ~s(stopped: {:on_board, "Build"}))) == []
  end

  test "a merge or a move that found the Card on no column put it in Draft" do
    for command <- ["merge_pull_request", "move_card"],
        do: assert(CommandResults.of(run(command, "stopped: :not_on_board")) == [column("Draft")])
  end

  test "a stop that is done asks the session to end; a label_only stop and a failed stop do not" do
    assert CommandResults.of(run("stop_engineer", "done")) == [:ending]
    assert CommandResults.of(run("stop_engineer", "done", %{"label_only" => true})) == []
    assert CommandResults.of(run("stop_engineer", "failed: :timeout")) == []
    assert CommandResults.of(run("start_engineer", "done")) == [:started]
  end

  # conductor#545: a restart of the Engineer starts a new session too, so the ask to end the old one is over.
  test "a restart_engineer that is done starts a session, as a start_engineer does" do
    assert CommandResults.of(run("restart_engineer", "done")) == [:started]
    assert CommandResults.of(run("restart_engineer", "failed: :timeout")) == []
  end

  # conductor#545: one reader of a done result. Only `done` is done: a Command that did another job, failed or stopped
  # is not, whatever words follow.
  test "only the result text done is done, for each result text of ObanUniqueJob" do
    assert CommandResults.of(run("start_engineer", "done")) == [:started]

    for result <- [
          "done: :branch_updated",
          "failed: :timeout",
          "stopped: {:on_board, \"Build\"}",
          "done.",
          nil
        ],
        do: assert(CommandResults.of(run("start_engineer", result)) == [], inspect(result))
  end

  test "each other Command changes no Fact" do
    assert CommandResults.of(run("review_code", "done")) == []

    assert CommandResults.of(%{card: "tech-lead", command: "tell_tech_lead", result: "done"}) ==
             []
  end
end
