defmodule Conductor.Runtime.Deploy.HandOverJobsTest do
  @moduledoc """
  A job that a hand-over stops (conductor#40, the Gap of the Card). The hand-over stops Oban with its grace period, so
  a job that still runs stays `executing`. "A job that the old copy left running starts again when the new copy starts
  its work" (guides/architecture/ui-and-operations.md, section 4; conductor#696): `ObanUniqueJob.PutBack` puts it back
  before the Oban of the new copy starts. Lifeline (`config/config.exs`) stays as the second guard.
  Each Oban here is one of the test, on the test database, with Lifeline's times cut to milliseconds.
  """

  # Not async: the Oban of each test uses the shared sandbox.
  use ExUnit.Case, async: false

  alias Conductor.DeployWorld
  alias Conductor.Runtime.ObanUniqueJob.PutBack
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

  test "the app runs Lifeline and the Pruner: a job still executing after 12 minutes goes back to the queue" do
    config = Application.fetch_env!(:conductor, Oban)
    assert config[:lifeline] == [rescue_after: {12, :minutes}]

    # The Pruner deletes only a job that ran, so it never deletes a job that a hand-over stopped (conductor#196).
    assert config[:pruner] == [max_age: {30, :days}]
    assert config[:plugins] == []
    refute Keyword.has_key?(config, :cron)
  end

  # The job of an old copy that stopped while the job ran: its stop has a grace period of 100 ms, and the job runs
  # longer.
  defp left_executing do
    start_supervised!(%{
      id: :old,
      start: {Oban, :start_link, [oban(shutdown_grace_period: 100)]},
      type: :supervisor
    })

    {:ok, job} = Oban.insert(@name, StuckWorker.new(%{}))
    DeployWorld.eventually(fn -> state(job) == "executing" end, "the job never ran")

    :ok = stop_supervised(:old)
    assert state(job) == "executing"
    job
  end

  # The new copy starts its work, in the order of the app. Lifeline keeps the 12 minutes of the app, so only the start
  # of the work puts the job back.
  defp start_new_copy do
    work = [PutBack, {Oban, oban([])}]

    start_supervised!(%{
      id: :new,
      start: {Supervisor, :start_link, [work, [strategy: :one_for_one]]},
      type: :supervisor
    })
  end

  test "a job that the old copy left running starts again when the new copy starts its work" do
    job = left_executing()
    start_new_copy()
    DeployWorld.eventually(fn -> state(job) == "completed" end, "the job did not run again")
  end

  # Oban runs no job that has no try left, and a stop is no failure of the Command.
  test "a job that the stop took in its last try starts again too" do
    job = left_executing()
    Repo.update_all(Oban.Job, set: [attempt: job.max_attempts])
    start_new_copy()
    DeployWorld.eventually(fn -> state(job) == "completed" end, "the job did not run again")
  end

  test "the app puts the jobs back right before Oban starts" do
    # The children of a supervisor, the last start first.
    started =
      for {id, _pid, _type, _modules} <- Supervisor.which_children(Conductor.WorkSupervisor),
          do: id

    assert [Oban, PutBack] = Enum.filter(started, &(&1 in [Oban, PutBack]))
  end

  test "a job that the hand-over stops stays executing, and the Lifeline of the new copy runs it again" do
    job = left_executing()

    # The new copy, with the Lifeline of the app, its times cut to milliseconds.
    new = oban(lifeline: [interval: 50, rescue_after: 100])
    start_supervised!(%{id: :new, start: {Oban, :start_link, [new]}, type: :supervisor})

    DeployWorld.eventually(
      fn -> state(job) == "completed" end,
      "Lifeline did not put the job back"
    )
  end
end
