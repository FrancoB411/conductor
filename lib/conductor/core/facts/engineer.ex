defmodule Conductor.Core.Facts.Engineer do
  @moduledoc """
  The state of one AI session, an Engineer's or the TechLead's (conductor#53): its Card (`tech-lead` for the
  TechLead), its tmux session, the last hook that changed the state and the time that the API got it. The StateKeeper
  builds it from the `EngineerHook` Facts of the session with the rules of `Conductor.Core.EngineerState`
  (conductor#121). `seq` is the sequence number of the newest hook of the session, also of a hook that changed nothing.

  `text` is what the Engineer said last: its last message at `Stop`, the API error and the last message at `StopFailure`
  (conductor#746), the message of a `Notification`, or the question of an `AskUserQuestion` dialog. `from` is the sender of the prompt at `UserPromptSubmit`: `owner`, `tech-lead` or
  `conductor`. `list` is the fingerprint of the TechLead's to-do list that the prompt at `UserPromptSubmit` names
  (`Conductor.Core.ToDo.fingerprint_in/1`, conductor#275), or nil. `hook` is nil while no hook changed the state, such as an Engineer that started with no hooks.

  `jobs` is the number of the session's own background jobs that still run (conductor#492): an idle Engineer with a job
  waits on it, not on a person.

  `refused` is the refusal of the AI Coding Tool's guard that the Engineer is stuck on, and `stuck` says how
  (`Conductor.Core.Stops.Known.stuck/2`, conductor#512): the refusal is its newest hook, or it ended its turn right
  after the refusal. Both are nil once a later hook moves past the refusal.

  `logged_out` is true when the session lost its login: a `StopFailure` with a login error ended its turn, and no
  prompt and no `StopFailure` of another error came since (conductor#564, conductor#746). Its Card then has the Stop
  `logged-out`.
  """

  alias Conductor.Core.Facts.Refusal
  alias Conductor.Core.Stops.Known

  @type t :: %__MODULE__{
          card: String.t(),
          session: String.t(),
          hook: String.t() | nil,
          at: DateTime.t() | nil,
          text: String.t() | nil,
          from: String.t() | nil,
          list: String.t() | nil,
          jobs: non_neg_integer(),
          refused: Refusal.t() | nil,
          stuck: Known.stuck(),
          logged_out: boolean(),
          seq: non_neg_integer()
        }

  @enforce_keys [:card, :session]
  defstruct [
    :card,
    :session,
    :hook,
    :at,
    :text,
    :from,
    :list,
    :refused,
    :stuck,
    jobs: 0,
    logged_out: false,
    seq: 0
  ]
end
