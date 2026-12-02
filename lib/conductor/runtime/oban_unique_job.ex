defmodule Conductor.Runtime.ObanUniqueJob do
  @moduledoc """
  Runs each Command once, as Conductor's only path out to the OutsideWorld (guides/architecture/boundary.md, rule 5).
  Oban keeps each Command as a job in SQLite, unique by Card, Command and fingerprint, so a Command picked again for
  the same fingerprint is dropped (guides/architecture/loop-and-state.md, section 5). Each Command runs with the system
  Scope.
  """

  use Oban.Worker,
    queue: :default,
    unique: [period: :infinity, keys: [:card, :command, :fingerprint]]

  alias Conductor.Commands.FreshStart
  alias Conductor.Commands.MergePullRequest
  alias Conductor.Commands.MoveCard
  alias Conductor.Commands.StartEngineer
  alias Conductor.Commands.TellEngineer
  alias Conductor.Core.CommandPicker
  alias Conductor.Scope

  @doc "Keeps `command` as a job, unless a job of the same Card, Command and fingerprint is kept already."
  @spec enqueue(CommandPicker.command()) :: :ok
  def enqueue(%{command: command, card: card, fingerprint: fingerprint}) do
    {:ok, _job} = Oban.insert(new(%{command: command, card: card, fingerprint: fingerprint}))
    :ok
  end

  @impl Oban.Worker
  def perform(%Oban.Job{
        args: %{"command" => "merge_pull_request", "card" => card, "fingerprint" => head}
      }),
      do: MergePullRequest.run(Scope.system(), %{card: card, head: head})

  def perform(%Oban.Job{args: %{"command" => "start_engineer", "card" => card}}),
    do: StartEngineer.run(Scope.system(), %{card: card})

  def perform(%Oban.Job{args: %{"command" => "fresh_start", "card" => card}}),
    do: FreshStart.run(Scope.system(), %{card: card})

  def perform(%Oban.Job{
        args: %{"command" => "tell_engineer", "card" => card, "fingerprint" => commit}
      }),
      do: TellEngineer.run(Scope.system(), %{card: card, commit: commit})

  def perform(%Oban.Job{
        args: %{"command" => "move_card", "card" => card, "fingerprint" => fingerprint}
      }),
      do:
        MoveCard.run(Scope.system(), %{card: card, column: CommandPicker.move_column(fingerprint)})
end
