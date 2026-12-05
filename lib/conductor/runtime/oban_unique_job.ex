defmodule Conductor.Runtime.ObanUniqueJob do
  @moduledoc """
  Runs each Command once, as Conductor's only path out to the OutsideWorld (guides/architecture/boundary.md, rule 5).
  Oban keeps each Command as a job in SQLite, unique by Card, Command and fingerprint, so a Command picked again for
  the same fingerprint is dropped while its job stays (guides/architecture/loop-and-state.md, section 5). Each Command
  runs with the system Scope.

  Oban keeps the job's args as JSON, so a kept Command names itself as text. ObanUniqueJob has one `perform/1` clause
  for each name of `Conductor.Core.CommandNames`, and that clause runs the Command module of the name through
  `Conductor.Runtime.CommandModules`; no job text becomes an atom (conductor#64).

  It owns Oban's jobs table, `oban_jobs` (guides/architecture/capacity.md, rule 3). Its jobs name a Card, or two other
  keys that are not Cards: `roadmap` (the Command redraw_roadmap) and the Account of the Command write_settings.

  **Bound:** the jobs of the open Cards, and the jobs of the last 30 days that name no Card. On Fri 2026-12-04 one Card
  had at most 15 jobs (54 keys, 426 jobs, in 4 days), and the keys that are not Cards gave about 25 jobs a day. So
  after 1,000 Card runs, with 10 open Cards, the table holds about 10 x 15 + 30 x 25 = 900 jobs. A job holds about 3 KB
  on average, so the table holds about 3 MB (docs/decisions/20261205042153-done-card-jobs-go.md).

  **Remover:** two removers. When a Card steps into Done, the StateKeeper deletes its row and has
  `ObanUniqueJob.Remover` delete the Card's jobs that ran, in one transaction. Then, at each `Engineers` Fact, it has
  the Remover delete the jobs of the Card that ran since, until no job of the Card waits: so the Commands that Done
  picks, such as the Stop Command, go after they run. Oban's Pruner (`pruner` in config/config.exs) deletes each job that ran more than 30
  days ago: the jobs that name no Card, and the jobs of a Card that left the Board with no Done, or that reached Done
  just before a restart. A job that waits or retries stays until it runs or Oban discards it.
  """

  use Oban.Worker,
    queue: :default,
    unique: [period: :infinity, keys: [:card, :command, :fingerprint]]

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.CommandNames
  alias Conductor.Core.CommandPicker
  alias Conductor.Runtime.CommandModules
  alias Conductor.Scope

  @doc """
  Keeps `command` as a job: `:ok`. When a job of the same Card, Command and fingerprint is kept already, it drops
  `command` and gives `:dropped`, so the API can say that the request did nothing.
  """
  @spec enqueue(CommandPicker.command()) :: :ok | :dropped
  def enqueue(%{command: _command, card: _card, fingerprint: _fingerprint} = command) do
    {:ok, job} = Oban.insert(new(command))
    if job.conflict?, do: :dropped, else: :ok
  end

  @doc """
  Cancels each Command of `card` that has not run yet, or that runs now, but the Stop Command: the Owner took the Card
  off the Board, so no Command may run for it (conductor#58). A Command that ran stays as it is.
  """
  @spec cancel_queued(String.t()) :: :ok
  def cancel_queued(card) do
    {:ok, _count} =
      Oban.cancel_all_jobs(
        from(job in Oban.Job,
          where: job.worker == ^inspect(__MODULE__),
          where: job.state in ["available", "scheduled", "retryable", "executing"],
          where: fragment("json_extract(?, '$.card')", job.args) == ^card,
          where: fragment("json_extract(?, '$.command')", job.args) != "stop_engineer"
        )
      )

    :ok
  end

  @impl Oban.Worker
  def perform(job)

  for name <- CommandNames.all() do
    def perform(%Oban.Job{args: %{"command" => unquote(Atom.to_string(name))} = args}),
      do: CommandModules.run(unquote(name), Scope.system(), params(unquote(name), args))
  end

  # The params of each Command module's run/2, from the job's args.
  defp params(name, %{"card" => card, "head" => head})
       when name in [:merge_pull_request, :review_code],
       do: %{card: card, head: head}

  # The Fresh Start of a failed code review names the reviewed commit (conductor#165).
  defp params(:fresh_start, %{"card" => card, "review" => commit}),
    do: %{card: card, review: commit}

  defp params(:tell_engineer, %{"card" => card, "fingerprint" => commit}),
    do: %{card: card, commit: commit}

  defp params(:move_card, %{"card" => card, "column" => column}),
    do: %{card: card, column: column}

  # The Command show_state carries the label, and whether the Stop ended (conductor#83).
  defp params(:show_state, %{"card" => card, "text" => text, "ended" => ended}),
    do: %{card: card, label: text, ended: ended}

  # The Command redraw_roadmap names the roadmap in the field card, its job's unique key (conductor#73).
  defp params(name, %{"card" => card, "text" => text})
       when name in [:report_change, :redraw_roadmap, :report_delay],
       do: %{card: card, text: text}

  # The Command post_checks carries the commit and each Check's result (conductor#54).
  defp params(:post_checks, %{"card" => card, "head" => head, "checks" => checks}),
    do: %{card: card, head: head, checks: checks}

  # The Stop Command at the end of an Engineer whose work goes on removes only the label (conductor#202).
  defp params(:stop_engineer, %{"card" => card, "label_only" => true}),
    do: %{card: card, label_only: true}

  # The Command write_settings names an Account in the field card: the job's unique key (conductor#72).
  defp params(:write_settings, %{"card" => account, "lifted" => lifted}),
    do: %{account: account, lifted: lifted}

  defp params(_name, %{"card" => card}), do: %{card: card}
end
