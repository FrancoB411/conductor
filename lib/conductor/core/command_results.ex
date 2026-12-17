defmodule Conductor.Core.CommandResults do
  @moduledoc """
  What a finished Command of Conductor changed on its Card (conductor#491). The StateKeeper reads each run of a Command
  as it writes the Action log, and turns its result into the Facts of its Card at once, so the Stops and the `card`
  query need not wait for the next read of a Sensor:

  - a merge that is done: the pull request is merged at its head (`{:merged, head}`);
  - a move that is done, or a put in Draft that is done: the Card's `Column` Fact, as the Board Sensor would send it. A
    merge or a move that found the Card on no column put it in Draft (`Conductor.Commands.Board.Draft`,
    `stopped: :not_on_board`);
  - a `stop_engineer` that is done: the Card's session is asked to end (`:ending`). A `label_only` run ends no session;
  - a `start_engineer` that is done: a new session runs, so the earlier ask to end is over (`:started`);
  - a `tell_engineer` that is done: the Engineer got the words of a person, which answer a refusal of the AI Coding
    Tool's guard before them (`:told`, conductor#492).

  Each other run, and each run that failed, changes no Fact.
  """

  alias Conductor.Core.Facts.Column

  @typedoc "One run of a Command, as ObanUniqueJob writes it into the Action log, with the job's args."
  @type run :: %{
          required(:card) => String.t(),
          required(:command) => String.t(),
          required(:result) => String.t(),
          optional(:args) => map(),
          optional(atom()) => term()
        }

  @typedoc "One change of the Facts of the run's Card."
  @type result :: {:merged, String.t()} | Column.t() | :ending | :started | :told

  @doc """
  The changes of the Facts of the Card of `run`.

      iex> Conductor.Core.CommandResults.of(%{card: "conductor#1", command: "move_card", result: "done", args: %{"column" => "Review"}})
      [%Conductor.Core.Facts.Column{card: "conductor#1", column: "Review"}]
      iex> Conductor.Core.CommandResults.of(%{card: "conductor#1", command: "move_card", result: "failed: :timeout", args: %{}})
      []
  """
  @spec of(run()) :: [result()]
  def of(%{command: "merge_pull_request", result: "done", args: %{"head" => head}})
      when is_binary(head),
      do: [{:merged, head}]

  def of(%{card: card, command: "move_card", result: "done", args: %{"column" => column}})
      when is_binary(column),
      do: [%Column{card: card, column: column}]

  def of(%{card: card, command: "move_into_build", result: "done"}),
    do: [%Column{card: card, column: "Build"}]

  def of(%{card: card, command: "put_in_draft", result: "done"}),
    do: [%Column{card: card, column: "Draft"}]

  def of(%{card: card, command: command, result: "stopped: :not_on_board"})
      when command in ["merge_pull_request", "move_card"],
      do: [%Column{card: card, column: "Draft"}]

  def of(%{command: "stop_engineer", result: "done", args: %{"label_only" => true}}), do: []
  def of(%{command: "stop_engineer", result: "done"}), do: [:ending]
  def of(%{command: "start_engineer", result: "done"}), do: [:started]
  def of(%{command: "tell_engineer", result: "done"}), do: [:told]
  def of(_run), do: []
end
