defmodule Conductor.Core.Facts.Refusal do
  @moduledoc """
  A Fact of a Card that the Refusals Sensor gives (conductor#222; docs/decisions/20261205191436-a-guard-refusal-is-a-wait.md): the
  AI Coding Tool's own guard, Claude Code's auto mode classifier, refused a tool call of the Card's Engineer. No setting
  of Conductor lifts such a refusal, so the StateKeeper records it as a Wait for the TechLead when a line of the Card
  names the call.

  - `tool`: the name of the refused tool, such as `Bash`.
  - `command`: the refused call: the command of a `Bash` call, else the tool and its input as JSON.
  - `description`: what the Engineer said the call does, or nil.
  - `reason`: the reason of the guard, such as `[Undermining Oversight]`.
  - `at`: the time of the refusal, in Unix seconds, from the Clock.
  - `line`: the line of the Card that names the call; nil until the StateKeeper finds it.
  - `commit`: the newest commit of the Card's pull request, or `""` before it has one; set by the StateKeeper.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          tool: String.t(),
          command: String.t(),
          description: String.t() | nil,
          reason: String.t(),
          at: integer(),
          line: String.t() | nil,
          commit: String.t() | nil
        }

  @enforce_keys [:card, :tool, :command, :reason, :at]
  defstruct [:card, :tool, :command, :description, :reason, :at, :line, :commit]
end
