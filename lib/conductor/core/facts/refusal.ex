defmodule Conductor.Core.Facts.Refusal do
  @moduledoc """
  A refusal of a tool call of the Card's Engineer by the AI Coding Tool's own guard, Claude Code's auto mode classifier
  (conductor#222): the EngineerState Sensor reads it from the `PermissionDenied` hook of the Engineer's session, and the
  Engineer's state keeps it while the Engineer is stuck on it (conductor#512;
  docs/decisions/20261217230830-a-refusal-holds-only-while-the-engineer-is-stuck.md). No setting of Conductor lifts such
  a refusal, so the Card gets a Wait when a line of the Card names the call.

  - `tool`: the name of the refused tool, such as `Bash`.
  - `command`: the refused call: the command of a `Bash` call, else the tool and its input as JSON.
  - `description`: what the Engineer said the call does, or nil.
  - `reason`: the reason of the guard, such as `[Undermining Oversight]`.
  - `at`: the time of the refusal, in Unix seconds, from the Clock; nil until the StateKeeper stamps its hook.
  - `line`: the line of the Card that names the call (`Conductor.Core.Refusals.named/2`); nil until the view of the
    Card's Stop finds it.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          tool: String.t(),
          command: String.t(),
          description: String.t() | nil,
          reason: String.t(),
          at: integer() | nil,
          line: String.t() | nil
        }

  @enforce_keys [:card, :tool, :command, :reason]
  defstruct [:card, :tool, :command, :description, :reason, :at, :line]
end
