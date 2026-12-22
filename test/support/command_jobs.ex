defmodule Conductor.Runtime.CommandJobs do
  @moduledoc """
  The tests' read of the Oban jobs of one Command of a Card (conductor#495, conductor#588), and their cancel
  (conductor#630). It lives in the boundary of Runtime, as it reads the tables of the Repo.

  It also writes a done Command into the job queue at the time of a scenario (conductor#545): the Stops read each done
  Command from Oban's jobs table, with its time on Conductor's Clock. No code of lib/ writes a done job, so this file
  lives here, not in lib/ (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.StateKeeper.StopView
  alias Conductor.Runtime.Storage.Repo

  @doc "The Oban jobs of the Command `command` for `card`, oldest first."
  @spec of(String.t(), String.t()) :: [Oban.Job.t()]
  def of(card, command) do
    Oban.Job
    |> Repo.all()
    |> Enum.filter(&(&1.args["card"] == card and &1.args["command"] == command))
    |> Enum.sort_by(& &1.id)
  end

  @doc """
  Keeps `command` as a job, as ObanUniqueJob keeps each picked Command, and marks it completed now, as run at `at` on
  the Clock with the result text `result`, with no run: the job queue then holds a Command that ran, as after a run before a restart. A later
  pick of the same Card, Command and fingerprint is dropped.
  """
  @spec completed(ObanUniqueJob.command(), DateTime.t(), String.t()) :: :ok
  def completed(%{card: card, command: command} = picked, at, result \\ "done") do
    :ok = ObanUniqueJob.enqueue(picked, "A test of conductor#545 keeps it.")
    newest = List.last(of(card, Atom.to_string(command)))

    {1, _rows} =
      Repo.update_all(
        from(job in Oban.Job,
          where: job.id == ^newest.id,
          update: [
            set: [
              state: "completed",
              inserted_at: ^at,
              attempted_at: ^at,
              completed_at: ^DateTime.utc_now(),
              meta:
                fragment(
                  "json_set(?, '$.result', ?, '$.at', ?)",
                  job.meta,
                  ^result,
                  ^DateTime.to_unix(at)
                )
            ]
          ]
        ),
        []
      )

    :ok
  end

  @doc """
  Keeps `command` as a job, as ObanUniqueJob keeps each picked Command, and marks it discarded after its 3 tries, the
  last at `at` with the error `error` (conductor#649): Oban runs it no more, as a `tell_engineer` to a session that no
  longer runs.
  """
  @spec discarded(ObanUniqueJob.command(), DateTime.t(), String.t()) :: :ok
  def discarded(%{card: card, command: command} = picked, at, error) do
    # A job that the queue keeps already is the one to discard (conductor#696).
    _kept = ObanUniqueJob.enqueue(picked, "A test of conductor#649 keeps it.")
    newest = List.last(of(card, Atom.to_string(command)))
    errors = [%{"attempt" => 3, "at" => DateTime.to_iso8601(at), "error" => error}]

    {1, _rows} =
      Repo.update_all(
        from(job in Oban.Job,
          where: job.id == ^newest.id,
          update: [
            set: [
              state: "discarded",
              attempt: 3,
              inserted_at: ^at,
              attempted_at: ^at,
              discarded_at: ^at,
              errors: ^errors
            ]
          ]
        ),
        []
      )

    :ok
  end

  @doc """
  The Owner's grant moves `card`, a Card in Draft whose Engineer ran in an earlier Build, into Build again
  (conductor#496): ObanUniqueJob keeps the move and runs it.
  """
  @spec grant_into_build(String.t()) :: :ok
  def grant_into_build(card) do
    :ok =
      ObanUniqueJob.enqueue(
        %{command: :move_into_build, card: card, fingerprint: "#{card}:grant-1"},
        "The Owner's grant: move #{card} into Build."
      )

    Oban.drain_queue(queue: :default)
    :ok
  end

  @doc """
  What the job queue tells the Stops of `card` at the next Clock Fact (`StateKeeper.StopView.of_jobs/1`,
  conductor#545): the results of its done Commands (`done`, nil for none) and its newest done Command that moves it
  (`acted`, nil for none).
  """
  @spec stops_view(String.t()) :: %{done: map() | nil, acted: map() | nil}
  def stops_view(card) do
    {:ok, jobs} = StopTable.done()
    view = StopView.of_jobs(jobs)
    %{done: view.done[card], acted: view.acted[card]}
  end

  @doc """
  Each job of the Command `command` for `card` ran at `at` on the Clock, and Oban queued it at `at`. Oban completes it
  now, so the order of the jobs stays the order of the calls. Raises when the Card has no such job.
  """
  @spec done_at(String.t(), String.t(), DateTime.t()) :: :ok
  def done_at(card, command, at) do
    {count, _rows} =
      Repo.update_all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == ^command,
          update: [
            set: [
              state: "completed",
              inserted_at: ^at,
              attempted_at: ^at,
              completed_at: ^DateTime.utc_now(),
              meta: fragment("json_set(?, '$.at', ?)", job.meta, ^DateTime.to_unix(at))
            ]
          ]
        ),
        []
      )

    if count > 0, do: :ok, else: raise("no #{command} job of #{card}")
  end

  @doc """
  Cancels each queued job of the Command `command` for `card`, such as the merge that the walk picked of a green,
  reviewed Card (conductor#630). A cancelled job is not in flight and is no failed Command, so a test of a Card in
  Review whose merge does not run sees the Stops of that Card.
  """
  @spec cancel(String.t(), String.t()) :: :ok
  def cancel(card, command) do
    {:ok, _count} =
      Oban.cancel_all_jobs(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) == ^command
        )
      )

    :ok
  end
end
