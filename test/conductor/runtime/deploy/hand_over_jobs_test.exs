defmodule Conductor.Runtime.Deploy.HandOverJobsTest do
  @moduledoc """
  A job that a hand-over stops (conductor#40, the Gap of the Card). The hand-over stops Oban with its grace period, so
  a job that still runs stays `executing`. Lifeline (`config/config.exs`) puts it back, and the new copy runs it.
  Each Oban here is one of the test, on the test database, with Lifeline's times cut to milliseconds.
  """

  # Not async: the Oban of each test uses the shared sandbox.
  use ExUnit.Case, async: false

  alias Conductor.DeployWorld
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StuckWorker

  @name Conductor.Runtime.Deploy.HandOverJobsTest.Oban

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # An Oban of a copy, as the app configures it, with its own name and queue.
  defp oban(more) do
    Application.fetch_env!(:conductor, Oban)
    |> Keyword.merge(name: @name, queues: [stuck: 1], testing: :disabled)
    |> Keyword.merge(more)
  end

  defp state(job), do: Repo.get!(Oban.Job, job.id).state

  test "the app runs Lifeline and the Pruner: a job still executing after 30 minutes goes back to the queue" do
    config = Application.fetch_env!(:conductor, Oban)
    assert config[:lifeline] == [rescue_after: {30, :minutes}]

    # The Pruner deletes only a job that ran, so it never deletes a job that a hand-over stopped (conductor#196).
    assert config[:pruner] == [max_age: {30, :days}]
    assert config[:plugins] == []
    refute Keyword.has_key?(config, :cron)
  end

  test "a job that the hand-over stops stays executing, and the Lifeline of the new copy runs it again" do
    # The old copy: its stop has a grace period of 100 ms, and the job runs longer.
    start_supervised!(%{
      id: :old,
      start: {Oban, :start_link, [oban(shutdown_grace_period: 100)]},
      type: :supervisor
    })

    {:ok, job} = Oban.insert(@name, StuckWorker.new(%{}))
    DeployWorld.eventually(fn -> state(job) == "executing" end, "the job never ran")

    :ok = stop_supervised(:old)
    assert state(job) == "executing"

    # The new copy, with the Lifeline of the app, its times cut to milliseconds.
    new = oban(lifeline: [interval: 50, rescue_after: 100])
    start_supervised!(%{id: :new, start: {Oban, :start_link, [new]}, type: :supervisor})

    DeployWorld.eventually(
      fn -> state(job) == "completed" end,
      "Lifeline did not put the job back"
    )
  end
end
