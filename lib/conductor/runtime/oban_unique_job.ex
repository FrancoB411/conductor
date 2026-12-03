defmodule Conductor.Runtime.ObanUniqueJob do
  @moduledoc """
  Runs each Command once, as Conductor's only path out to the OutsideWorld (guides/architecture/boundary.md, rule 5).
  Oban keeps each Command as a job in SQLite, unique by Card, Command and fingerprint, so a Command picked again for
  the same fingerprint is dropped (guides/architecture/loop-and-state.md, section 5). Each Command runs with the system
  Scope.

  Oban keeps the job's args as JSON, so a kept Command names itself as text. ObanUniqueJob has one `perform/1` clause
  for each name of `Conductor.Core.CommandNames`, and that clause runs the Command module of the name through
  `Conductor.Runtime.CommandModules`; no job text becomes an atom (conductor#64).
  """

  use Oban.Worker,
    queue: :default,
    unique: [period: :infinity, keys: [:card, :command, :fingerprint]]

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

  @impl Oban.Worker
  def perform(job)

  for name <- CommandNames.all() do
    def perform(%Oban.Job{args: %{"command" => unquote(Atom.to_string(name))} = args}),
      do: CommandModules.run(unquote(name), Scope.system(), params(unquote(name), args))
  end

  # The params of each Command module's run/2, from the job's args.
  defp params(:merge_pull_request, %{"card" => card, "head" => head}),
    do: %{card: card, head: head}

  defp params(:tell_engineer, %{"card" => card, "fingerprint" => commit}),
    do: %{card: card, commit: commit}

  defp params(:move_card, %{"card" => card, "column" => column}),
    do: %{card: card, column: column}

  # shortcut: old-form move Card Commands, removed by conductor#79
  defp params(:move_card, %{"card" => card, "fingerprint" => fingerprint}),
    do: %{card: card, column: old_form_column(fingerprint)}

  defp params(_name, %{"card" => card}), do: %{card: card}

  # The column of an old-form move: the Stage after the last colon of its fingerprint `<card>:<stage>`.
  # shortcut: old-form move Card Commands, removed by conductor#79
  defp old_form_column(fingerprint) do
    case fingerprint |> String.split(":") |> List.last() do
      "draft" -> "Draft"
      "build" -> "Build"
      "review" -> "Review"
      "done" -> "Done"
    end
  end
end
