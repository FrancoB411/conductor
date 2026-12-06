defmodule Conductor.Core.Facts.Engineer do
  @moduledoc """
  The state of one Engineer, from its state line (conductor#53): its Card, its tmux session, the last Claude Code hook
  that wrote the line and the time that the hook wrote it.

  `text` is what the Engineer said last: its last message at `Stop`, the message of a `Notification`, or the question of
  an `AskUserQuestion` dialog. `from` is the sender of the prompt at `UserPromptSubmit`: `owner`, `tech-lead` or
  `conductor`. `list` is the fingerprint of the TechLead's to-do list that the prompt at `UserPromptSubmit` names
  (`Conductor.Core.ToDo.fingerprint_in/1`, conductor#275), or nil. `hook` is nil while the session has no state line, such as an Engineer that started with no hooks.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          session: String.t(),
          hook: String.t() | nil,
          at: DateTime.t() | nil,
          text: String.t() | nil,
          from: String.t() | nil,
          list: String.t() | nil
        }

  @enforce_keys [:card, :session]
  defstruct [:card, :session, :hook, :at, :text, :from, :list]
end
