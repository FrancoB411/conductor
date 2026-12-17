defmodule Conductor.Core.Facts.Engineer do
  @moduledoc """
  The state of one AI session, an Engineer's or the TechLead's (conductor#53): its Card (`tech-lead` for the
  TechLead), its tmux session, the last hook that changed the state and the time that the API got it. The StateKeeper
  builds it from the `EngineerHook` Facts of the session with the rules of `Conductor.Core.EngineerState`
  (conductor#121). `seq` is the sequence number of the newest hook of the session, also of a hook that changed nothing.

  `text` is what the Engineer said last: its last message at `Stop`, the message of a `Notification`, or the question of
  an `AskUserQuestion` dialog. `from` is the sender of the prompt at `UserPromptSubmit`: `owner`, `tech-lead` or
  `conductor`. `list` is the fingerprint of the TechLead's to-do list that the prompt at `UserPromptSubmit` names
  (`Conductor.Core.ToDo.fingerprint_in/1`, conductor#275), or nil. `hook` is nil while no hook changed the state, such as an Engineer that started with no hooks.

  `jobs` is the number of the session's own background jobs that still run (conductor#492): an idle Engineer with a job
  waits on it, not on a person. `prompted_at` is the time of the newest prompt of the TechLead or of the Owner, which
  answers each refusal of the AI Coding Tool's guard before it (`Conductor.Core.Refusals`), whatever hook came after
  it.
  """

  @type t :: %__MODULE__{
          card: String.t(),
          session: String.t(),
          hook: String.t() | nil,
          at: DateTime.t() | nil,
          text: String.t() | nil,
          from: String.t() | nil,
          list: String.t() | nil,
          jobs: non_neg_integer(),
          prompted_at: DateTime.t() | nil,
          seq: non_neg_integer()
        }

  @enforce_keys [:card, :session]
  defstruct [:card, :session, :hook, :at, :text, :from, :list, :prompted_at, jobs: 0, seq: 0]
end
