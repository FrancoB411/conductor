defmodule Conductor.Test.CommandRuns do
  @moduledoc """
  One run of a Command as ObanUniqueJob logs it (`ObanUniqueJob.Log`), for the tests of conductor#491: the StateKeeper
  writes the entry into the Action log and turns its result into the Facts of its Card.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Runtime],
    exports: []

  alias Conductor.Runtime.StateKeeper

  @doc """
  Logs one run of `command` for `card` with its `result`, as the text of the Action log gives it, and the job's `args`:
  what `StateKeeper.log_action/1` answers.
  """
  @spec log(String.t(), String.t(), String.t(), map()) :: :ok | :error
  def log(card, command, result, args \\ %{}),
    do:
      StateKeeper.log_action(%{
        card: card,
        command: command,
        reason: "A test of conductor#491.",
        result: result,
        args: Map.merge(%{"card" => card, "command" => command}, args)
      })
end
