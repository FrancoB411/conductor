defmodule Conductor.Core.CommandResults do
  @moduledoc """
  What a finished Command of Conductor changed on its Card (conductor#491). The StateKeeper reads each run of a Command
  as it writes the Action log, and turns its result into the Facts of its Card at once, so the Stops and the `card`
  query need not wait for the next read of a Sensor. The Stops read the same results from the job queue at each Clock
  Fact, so a restart keeps them (conductor#545):

  - a merge that is done: the pull request is merged at its head (`{:merged, head}`);
  - a move that is done, or a put in Draft that is done: the Card's `Column` Fact, as the Board Sensor would send it. A
    merge or a move that found the Card on no column put it in Draft (`Conductor.Commands.Board.Draft`,
    `stopped: :not_on_board`);
  - a `stop_engineer` that is done: the Card's session is asked to end (`:ending`). A `label_only` run ends no session;
  - a `start_engineer` or a `restart_engineer` that is done: a new session runs, so the earlier ask to end is over
    (`:started`).

  Each other run, and each run that is not done (`done?/1`), changes no Fact.

  `ObanUniqueJob.Log` gives each run one result text: `done`; `done: <what>`, for a Command that did another job than
  its own, such as a merge that only updated the branch behind master; `failed: <why>`; `stopped: <why>`. Only `done`
  is done: one function of this module reads that text, and each reader of a result reads it through `of/1`
  (conductor#545).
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
  @type result :: {:merged, String.t()} | Column.t() | :ending | :started

  @doc """
  The changes of the Facts of the Card of `run`.

      iex> Conductor.Core.CommandResults.of(%{card: "conductor#1", command: "move_card", result: "done", args: %{"column" => "Review"}})
      [%Conductor.Core.Facts.Column{card: "conductor#1", column: "Review"}]
      iex> Conductor.Core.CommandResults.of(%{card: "conductor#1", command: "move_card", result: "failed: :timeout", args: %{}})
      []
  """
  @spec of(run()) :: [result()]
  def of(%{card: card, command: command, result: "stopped: :not_on_board"})
      when command in ["merge_pull_request", "move_card"],
      do: [%Column{card: card, column: "Draft"}]

  def of(%{result: result} = run), do: if(done?(result), do: done(run), else: [])

  # True when `result`, the result text of a run, says that its Command did its own job: the one reader of that text. A
  # Command that did another job (`done: <what>`), failed or stopped is not done.
  defp done?(result), do: result == "done"

  # The changes of a run that is done.
  defp done(%{command: "merge_pull_request", args: %{"head" => head}}) when is_binary(head),
    do: [{:merged, head}]

  defp done(%{card: card, command: "move_card", args: %{"column" => column}})
       when is_binary(column),
       do: [%Column{card: card, column: column}]

  defp done(%{card: card, command: "move_into_build"}), do: [%Column{card: card, column: "Build"}]
  defp done(%{card: card, command: "put_in_draft"}), do: [%Column{card: card, column: "Draft"}]
  defp done(%{command: "stop_engineer", args: %{"label_only" => true}}), do: []
  defp done(%{command: "stop_engineer"}), do: [:ending]

  defp done(%{command: command}) when command in ["start_engineer", "restart_engineer"],
    do: [:started]

  defp done(_run), do: []
end
