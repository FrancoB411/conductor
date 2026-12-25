defmodule Conductor.Core.Facts.EngineerHook do
  @moduledoc """
  A Fact that the EngineerState Sensor gives (conductor#121; guides/architecture/loop-and-state.md, section 3): one hook
  of an AI session, which the hook script of the session sent to the API. The StateKeeper records it, and gives it the
  next sequence number of its session (`seq`), so two hooks of one session that arrive at once both count, one after
  the other.

  - `session`: the Card of the Engineer, or `:tech_lead` for the TechLead's session.
  - `session_id`: the id that the AI Coding Tool gives the session, which tells a late hook of an older session of the
    Card from a hook of the newer one (conductor#764); nil when the input has none.
  - `hook`: the name of the hook in the AI Coding Tool, such as `Stop` or `PostToolUse`.
  - `at`: the time that the API got the hook, from the Clock: the StateKeeper stamps the time of its last `Clock` Fact
    when it records the hook, so it is nil until then. Never the Engineer's own time.
  - `agent_id`: the subagent that ran the hook, or nil for the main agent of the session.
  - `tool`: the tool of a `PreToolUse` or `PostToolUse` hook, else nil.
  - `notification`: the type of a `Notification` hook, such as `permission_prompt`, else nil.
  - `text`: what the session said: its last message at `Stop`, the message of a `Notification`, or the first question
    of an `AskUserQuestion` dialog; else nil.
  - `from`: the sender of the prompt of `UserPromptSubmit`: `owner`, `tech-lead` or `conductor`; else nil.
  - `list`: the fingerprint of the TechLead's to-do list that the prompt of `UserPromptSubmit` names
    (`Conductor.Core.ToDo.fingerprint_in/1`, conductor#275), else nil.
  - `background?`: true for the `PostToolUse` of a Bash call with `run_in_background: true`, which starts a background
    job (conductor#492); else false.
  - `jobs`: at `Stop`, the number of background tasks that still run, from the `background_tasks` array of the hook
    input (conductor#492); nil when the input has no such array, and for every other hook.
  - `error`: for a `StopFailure` hook, the error that ended the turn, such as `authentication_failed` for a lost login
    (conductor#564); else nil.
  - `refusal`: for a `PermissionDenied` hook, the call that the AI Coding Tool's guard refused, its reason and the
    Engineer's description of it (conductor#512), with no time yet; else nil.
  - `seq`: the sequence number of the hook in its session, from 1; nil until the StateKeeper records it.
  """

  @type session :: String.t() | :tech_lead

  @type t :: %__MODULE__{
          session: session(),
          session_id: String.t() | nil,
          hook: String.t(),
          at: DateTime.t() | nil,
          agent_id: String.t() | nil,
          tool: String.t() | nil,
          notification: String.t() | nil,
          text: String.t() | nil,
          from: String.t() | nil,
          list: String.t() | nil,
          background?: boolean(),
          jobs: non_neg_integer() | nil,
          error: String.t() | nil,
          refusal: Conductor.Core.Facts.Refusal.t() | nil,
          seq: pos_integer() | nil
        }

  @enforce_keys [:session, :hook]
  defstruct [
    :session,
    :session_id,
    :hook,
    :at,
    :agent_id,
    :tool,
    :notification,
    :text,
    :from,
    :list,
    :jobs,
    :seq,
    :refusal,
    :error,
    background?: false
  ]
end
