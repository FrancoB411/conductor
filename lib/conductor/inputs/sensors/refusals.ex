defmodule Conductor.Inputs.Sensors.Refusals do
  @moduledoc """
  The Refusals Sensor (conductor#222; docs/decisions/20261205191436-a-guard-refusal-is-a-wait.md): a push Sensor that the API calls
  when the PermissionDenied hook of an Engineer session reports that the AI Coding Tool's own guard, Claude Code's
  auto mode classifier, refused a tool call. It takes the time of the refusal from the Clock, and sends one `Refusal`
  Fact of the Card to the StateKeeper, which records it when a line of the Card names the call.

  The command of the Fact is the command of a `Bash` call, else the tool and its input as JSON. Its description is the
  `description` that the Engineer gave the call, when it gave one.
  """

  alias Conductor.Core.Facts.Refusal
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Runtime.StateKeeper

  @doc """
  Records that the guard of the Engineer of `card` refused a call of the tool `tool` with the input `input`, for
  `reason`. Gives what the StateKeeper did with it.
  """
  @spec record(String.t(), String.t(), map(), String.t()) ::
          :recorded | :repeat | :not_named | :error
  def record(card, tool, input, reason),
    do:
      StateKeeper.refused(%Refusal{
        card: card,
        tool: tool,
        command: command(tool, input),
        description: description(input),
        reason: reason,
        at: Clock.now()
      })

  defp command("Bash", %{"command" => command}) when is_binary(command), do: command
  defp command(tool, input), do: "#{tool} #{Jason.encode!(input)}"

  defp description(%{"description" => description}) when is_binary(description), do: description
  defp description(_input), do: nil
end
