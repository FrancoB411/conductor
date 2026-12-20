defmodule Conductor.Runtime.RedCITest do
  @moduledoc """
  A red CI on a Card's pull request gives its Engineer one prompt (conductor#66): ObanUniqueJob keeps one TellEngineer
  job for one red commit, however many walks publish it, and the loop of the walking skeleton tells the Engineer once,
  then moves the Card to Review after a green commit.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use ExUnit.Case, async: false

  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Lifecycle
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.Poller
  alias Conductor.Runtime.Storage.Repo

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  # Integration: the CommandPicker and ObanUniqueJob on the test database.
  test "one red commit published by 100 walks gives one TellEngineer job", %{card: card} do
    pull_request = %Conductor.Core.Facts.PullRequest{
      card: card,
      number: 1,
      head: "c0ffee1",
      ci: "failure",
      ci_commit: "c0ffee1"
    }

    # `spec: []`: the Card's text passes SpecValid (conductor#199). The repo requires no check (conductor#408).
    required = %Conductor.Core.Facts.RequiredChecks{card: card, commit: "c0ffee1"}

    {walk, _results} =
      Lifecycle.walk(
        card,
        %{
          column: "Build",
          approved: @approved,
          spec: [],
          pull_request: pull_request,
          required_checks: required
        },
        %{}
      )

    event =
      struct!(
        CardChanged,
        Map.merge(Map.delete(walk, :check), %{
          card: card,
          column: "Build",
          head: "c0ffee1",
          failed_commits: ["c0ffee1"]
        })
      )

    for _walk <- 1..100, do: :ok = EventBus.publish(event)

    # ObanUniqueJob keys the tell by the red commit it names (conductor#574).
    assert [
             %{
               "card" => ^card,
               "command" => "tell_engineer",
               "commit" => "c0ffee1",
               "fingerprint" => "v1:" <> _,
               "reason" => "Told the Engineer: CI failed on commit c0ffee1."
             }
           ] =
             Repo.all(
               from(job in Oban.Job,
                 where: fragment("json_extract(?, '$.command')", job.args) == "tell_engineer",
                 select: job.args
               )
             )
  end

  # End-to-end on the walking skeleton: the Poller's loop, the test GitHost and the test Engineer.
  test "the loop tells the Engineer once about a red CI, and a green commit moves the Card to Review",
       %{
         card: card
       } do
    every = Application.fetch_env!(:conductor, Poller)[:every]

    start_supervised!(
      Poller.child_spec(run: &Board.read_all/0, every: every, mode: :manual, name: __MODULE__)
    )

    Fake.add_card(card)
    Fake.move(card, "Build")
    tick()
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_failed(card)
    tick()
    tick()

    assert FakeAISession.prompts() == [{card, "commit-1"}]

    Fake.push(card, "commit-2")
    tick()
    Fake.ci_passed(card)
    tick()

    # The code review of the green commit runs in Build, and the next tick reads its Pass (conductor#630).
    tick()

    assert FakeAISession.prompts() == [{card, "commit-1"}]
    assert FakeAISession.fresh_starts() == []
    assert Fake.column(card) == {:ok, "Review"}
  end

  # One tick of the Poller, then the Commands it picked (Oban runs no queue in the tests: config/test.exs).
  defp tick do
    assert Periodic.Test.sync_tick(__MODULE__) == {:ok, :normal}
    Oban.drain_queue(queue: :default)
  end
end
