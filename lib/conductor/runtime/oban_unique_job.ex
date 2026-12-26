defmodule Conductor.Runtime.ObanUniqueJob do
  @moduledoc """
  Runs each Command once, as Conductor's only path out to the OutsideWorld (guides/architecture/boundary.md, rule 5).
  Oban keeps each Command as a job in SQLite, unique by Card, Command and fingerprint, so a Command picked again for
  the same fingerprint is dropped while its job stays (guides/architecture/loop-and-state.md, section 5). Each Command
  runs with the system Scope.

  A Command that fails gives `{:error, reason}`, and Oban runs it again later. Each job has 3 tries: the 2nd comes 5
  minutes after the 1st, and the 3rd 25 minutes after the 2nd, so all 3 end within 30 minutes of the first, past a Gitea
  restart such as the nightly backup. After the 3rd failed try Oban discards the job and runs it no more; its
  `conductor-error` Stop stays open and becomes a Delay (conductor#309;
  docs/decisions/20261207185253-a-command-stops-after-3-tries.md). A snooze spends no try. A Command that stops gives
  `{:cancel, reason}`: Oban cancels its job and runs it no more at once (conductor#49;
  docs/decisions/20261205235729-commands-try-to-pass-their-checks.md).

  Oban keeps the job's args as JSON, so a kept Command names itself as text. ObanUniqueJob has one `perform/1` clause
  for each name of `Conductor.Core.CommandNames`, which `Conductor.Runtime.CommandModules` lists, and that clause runs the Command module of the name through
  `Conductor.Runtime.CommandModules`; no job text becomes an atom (conductor#64). Each Command module turns the job's
  args into its own params (`use Conductor.Command`, option `params`), so ObanUniqueJob names no Command (conductor#249).

  Each job carries the Reason of its Command (conductor#59), which the EventBus gives from the Event that picked it, or
  the API from the person who asked. The Reason is no unique key, so a Command picked again for another Reason is still
  dropped. After each run, its helper `ObanUniqueJob.Log` writes one entry into the Action log of the Card: the Command,
  its Reason and its result. It keeps the result text in the job too, so the job queue tells a merge from a branch
  update after a restart (conductor#545).

  It owns Oban's jobs table, `oban_jobs` (guides/architecture/capacity.md, rule 3). Its jobs name a Card, or another
  key that is no Card: `roadmap` (the Command that redraws the roadmap), the Account of the Command that writes the
  settings of a grant, or `tech-lead` (its start, its to-do list, and the email that says that it does not answer).

  **Bound:** the jobs of the open Cards, and the jobs of the last 30 days that name no Card. On Fri 2026-12-04 one Card
  had at most 15 jobs (54 keys, 426 jobs, in 4 days), and the keys that are not Cards gave about 25 jobs a day. So
  after 1,000 Card runs, with 10 open Cards, the table holds about 10 x 15 + 30 x 25 = 900 jobs. A job holds about 3 KB
  on average, so the table holds about 3 MB (docs/decisions/20261205042153-done-card-jobs-go.md).

  **Remover:** two removers. When a Card steps into Done, the StateKeeper has `ObanUniqueJob.Remover` delete the Card's
  jobs that ran. Then, at each `Engineers` Fact that finds no Engineer of the Card, it has
  the Remover delete the jobs of the Card that ran since, until no job of the Card waits: so the Commands that Done
  picks, such as the Stop Command, go after they run. A discarded job goes the same way. Oban's Pruner (`pruner` in config/config.exs) deletes each job that ran more than 30
  days ago: the jobs that name no Card, and the jobs of a Card that left the Board with no Done, or that reached Done
  just before a restart. A job that waits or retries stays until it runs or Oban discards it, at most 30 minutes after
  its first try.

  **Home:** the job queue: the `oban_jobs` table is the job queue itself
  (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  # The tries of each job (conductor#309).
  @tries 3

  use Oban.Worker,
    queue: :default,
    max_attempts: @tries,
    unique: [period: :infinity, keys: [:card, :command, :fingerprint]]

  import Ecto.Query, only: [from: 2]

  # The specs name a Card as `binary()`, not `String.t()`, so the module stays within the limit of its dependencies.
  alias Conductor.Core.Fingerprinter
  alias Conductor.Runtime.CommandModules
  alias Conductor.Runtime.ObanUniqueJob.Log
  alias Conductor.Runtime.ObanUniqueJob.Remover
  alias Conductor.Scope

  # The name of each Command that runs for a Card off the Board too, as its job names it (`run_off_board: true`).
  @run_off_board CommandModules.run_off_board()

  @typedoc """
  A picked Command (`Conductor.Core.CommandPicker.command/0`): its name, its Card, its fingerprint, and its own params.
  """
  @type command :: %{
          required(:command) => atom(),
          required(:card) => binary(),
          required(:fingerprint) => binary(),
          optional(atom()) => term()
        }

  @doc """
  Keeps `command` as a job, with `reason`, the Reason of the Command (conductor#59): `:ok`. When a job of the same Card,
  Command and fingerprint is kept already, it drops `command` and gives `:dropped`, so the API can say that the request
  did nothing. A fix Command gets its fingerprint here, the Fingerprinter's hash of its name and of the params that its
  module declares as its input (`Fingerprinter.key/2`, conductor#574), so it runs once for each input: the
  CommandPicker cannot hash, as Lynx models no SHA-256.

  A Command with `once_in` seconds, such as the email to the Owner, is dropped only for that time after a job of the
  same Card, Command and fingerprint (conductor#782). After it, the same Command runs again.
  """
  @spec enqueue(command(), binary()) :: :ok | :dropped
  def enqueue(%{command: _command, card: _card, fingerprint: _fingerprint} = command, reason)
      when is_binary(reason) do
    command = %{
      command
      | fingerprint: Fingerprinter.key(command, CommandModules.inputs(command.command))
    }

    unique = [period: command[:once_in] || :infinity]
    {:ok, job} = Oban.insert(new(put_in(command[:reason], reason), unique: unique))

    if job.conflict?, do: :dropped, else: :ok
  end

  @doc """
  Cancels each Command of `card` that has not run yet, or that runs now, but the Commands that declare
  `run_off_board: true`, such as the Stop Command: the Owner took the Card off the Board, so no other Command may run
  for it (conductor#58). A Command that ran stays as it is.
  """
  @spec cancel_queued(binary()) :: :ok
  def cancel_queued(card) do
    {:ok, _count} =
      Oban.cancel_all_jobs(
        from(job in Oban.Job,
          where: job.worker == ^inspect(__MODULE__),
          where: job.state in ["available", "scheduled", "retryable", "executing"],
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) not in ^@run_off_board
        )
      )

    :ok
  end

  @doc "The session of `card` that started after a stop of its Engineer ran (`Remover.started_again/1`, conductor#741)."
  @spec started_again(binary()) :: %{binary() => binary()}
  defdelegate started_again(card), to: Remover

  # The seconds before the next try of a job: 5 minutes after its 1st try failed, then 25 minutes (conductor#309).
  @impl Oban.Worker
  def backoff(%{attempt: 1}), do: 5 * 60
  def backoff(_job), do: 25 * 60

  @impl Oban.Worker
  def perform(job)

  for name <- CommandModules.names() do
    def perform(%Oban.Job{args: %{"command" => unquote(Atom.to_string(name))} = args} = job),
      do: Log.write(job, CommandModules.run(unquote(name), Scope.system(), args))
  end
end
