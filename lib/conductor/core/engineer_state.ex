defmodule Conductor.Core.EngineerState do
  @moduledoc """
  The rules that give the state of an AI session from its hooks (conductor#121; guides/architecture/loop-and-state.md,
  section 3): working, idle, or asking the Owner in a dialog. The functions are pure: the StateKeeper keeps the state
  of each session, an `Engineer`, and gives each new `EngineerHook` Fact to `next/2` in the order of their sequence
  numbers.

  - `UserPromptSubmit` starts a turn: the session works, and the state names the sender of the prompt (`from/2`).
  - `Stop` ends a turn: the session is idle, between turns, and the state holds its last message.
  - A dialog opens at a `Notification` of a permission dialog (`permission_prompt`), and at the `PreToolUse` of an
    `AskUserQuestion` dialog: the session asks. A `permission_prompt` while a dialog is open keeps the dialog's hook,
    its time and its text (conductor#536): Claude Code sends it about 6 s after the question, for the same dialog.
  - A dialog closes only at `UserPromptSubmit`, or at the `PostToolUse` of the main agent: the Owner answered, and the
    tool ran.
  - The end of a tool call (`PostToolUse`), of the main agent or of a subagent, proves that a session with no known
    state works (conductor#764): a Deploy can lose the prompt hook before it. The state names no sender, because the
    prompt is unknown.
  - Each other hook of a subagent (its input has an `agent_id`) changes no state. So the end of a subagent's tool never
    closes a dialog of the main agent.
  - The session's own background jobs (conductor#492): the `PostToolUse` of a Bash call of the main agent with
    `run_in_background: true` opens one job. The `Stop` that ends a turn gives the number of background tasks that
    still run, so the `Stop` of the turn that Claude Code starts at the end of a job closes it. Claude Code sends no
    hook of its own at the end of a job: its hooks reference names none (code.claude.com/docs/en/hooks, "Stop input").
    A `Stop` with no such list keeps the count, and the next prompt closes each job. An idle session with a job waits
    on it, not on a person (`Conductor.Core.Stops`).
  - A refusal of the AI Coding Tool's guard (`PermissionDenied`, of the main agent or of a subagent) makes the session
    stuck on it, and the state keeps the refused call (`refused`, conductor#512). The end of the turn right after the
    refusal keeps it, and so does each idle notice after that end (`Conductor.Core.Stops.Known.stuck/2`). Each other
    hook moves past it, and the state drops it.
  - A `StopFailure` with a login error (`authentication_failed` or `oauth_org_not_allowed`) ends the turn with a lost
    login (conductor#564): the session is logged out, and the state holds the message of the session. Claude Code
    sends it in place of `Stop` (`test/fixtures/hooks/stop_failure_login.json`). The next prompt clears it. Each other
    hook keeps it, but a `StopFailure` of another error, which says that the API took the login.
  - A `StopFailure` of any other error, such as `rate_limit`, ends the turn on an API error (conductor#746): the session
    is idle, and its text names the error, then gives its last message
    (`test/fixtures/hooks/stop_failure_rate_limit.json`). Conductor may type into it, as after a `Stop`. It moves past a
    refusal of the guard, so the Card's Stop names the error.
  - Every other hook, such as a `PreToolUse` of another tool, a `PostToolUse` of a session with a known state and
    no open dialog, or a `Notification` of an idle prompt, changes no state. So a tool call never
    hides the sender of the prompt before it.

  Each hook counts in `seq`, also one that changes no state.
  """

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Core.Stops.Known

  # The hooks after which a session works, and the hooks of an open dialog: the one list of each (conductor#536).
  @working ~w(UserPromptSubmit PostToolUse)
  @asking ~w(Notification PreToolUse)

  # The errors of a `StopFailure` that say the session lost its login (code.claude.com/docs/en/hooks, "StopFailure").
  @login_errors ~w(authentication_failed oauth_org_not_allowed)

  # The tags that start a prompt that the AI Coding Tool typed, not a person.
  @typed_by_tool [
    "<task-notification>",
    "<command-",
    "<local-command-",
    "<system-reminder>",
    "<bash-",
    "<user-prompt-submit-hook>",
    "Caveat:"
  ]

  @doc """
  The state of the session after `hook`, where `engineer` is its state before the hook, or nil before its first hook.
  """
  @spec next(Engineer.t() | nil, EngineerHook.t()) :: Engineer.t()
  def next(nil, %EngineerHook{session: session} = hook),
    do: next(%Engineer{card: card(session), session: nil}, hook)

  def next(%Engineer{} = engineer, %EngineerHook{seq: seq} = hook) do
    stuck = Known.stuck(engineer.stuck, kind(hook))

    %{
      state(engineer, hook)
      | seq: seq || engineer.seq + 1,
        stuck: stuck,
        refused: refused(stuck, engineer, hook)
    }
  end

  @typedoc """
  The sender of a prompt: the Owner, the TechLead, Conductor, or the Engineer, which names the session itself, the AI
  Coding Tool and its harness.
  """
  @type sender :: String.t()

  @doc """
  The sender of the prompt of the hook `hook` with the hook input `input` (conductor#524), the one rule of it, which the
  EngineerState Sensor, the hook route of the TechLead's chat and the Measures Sensor call; nil for a hook that is no
  prompt.

  - `tech-lead` for a prompt that holds the marker `from=tech-lead`, and `conductor` for one that holds `from=conductor`
    (the prompt files of `priv/prompts/`).
  - `engineer` for a prompt that holds any other `<!-- from=` marker, and for a prompt that the AI Coding Tool typed: the
    turn that Claude Code starts at the end of a background job (`<task-notification>`, as
    `test/fixtures/hooks/wake_up.json` holds it), a slash command or its output, a reminder, a shell line, or the
    output of a hook. Its tag starts the prompt.
  - `owner` for any other prompt, and for a prompt with no text.

      iex> Conductor.Core.EngineerState.from("UserPromptSubmit", %{"prompt" => "build 446"})
      "owner"

      iex> Conductor.Core.EngineerState.from("UserPromptSubmit", %{"prompt" => "<task-notification>"})
      "engineer"
  """
  @spec from(String.t(), map()) :: sender() | nil
  def from("UserPromptSubmit", %{"prompt" => prompt}) when is_binary(prompt) do
    cond do
      prompt =~ "from=tech-lead" -> "tech-lead"
      prompt =~ "from=conductor" -> "conductor"
      prompt =~ "<!-- from=" -> "engineer"
      String.starts_with?(String.trim_leading(prompt), @typed_by_tool) -> "engineer"
      true -> "owner"
    end
  end

  def from("UserPromptSubmit", _input), do: "owner"
  def from(_hook, _input), do: nil

  @doc """
  The state of the session of `engineer` from its newest hook that set a state (conductor#536): `:working` after a
  prompt or a tool that ran, `:asking` while a dialog is open, `:idle` after the end of a turn, and nil before its
  first such hook or with no session. `Conductor.Core.Stops` reads it.
  """
  @spec state(Engineer.t() | nil) :: :working | :asking | :idle | nil
  def state(%Engineer{hook: hook}) when hook in @working, do: :working
  def state(%Engineer{hook: hook}) when hook in @asking, do: :asking
  def state(%Engineer{hook: hook}) when is_binary(hook), do: :idle
  def state(_engineer), do: nil

  @doc """
  True when the session of `engineer` ended its turn and waits for a prompt, so Conductor may type into it: the state of
  `Stop`, and of an API error (`api_error?/1`, conductor#746). It does not say that the session answered its prompt:
  only a `Stop` does (`Conductor.Core.Facts.Unanswered`).
  """
  @spec between_turns?(Engineer.t() | nil) :: boolean()
  def between_turns?(%Engineer{hook: "Stop"}), do: true
  def between_turns?(engineer), do: api_error?(engineer)

  @doc "True when the newest turn of `engineer` ended on an API error that is no lost login (conductor#746)."
  @spec api_error?(Engineer.t() | nil) :: boolean()
  def api_error?(%Engineer{hook: "StopFailure", logged_out: false}), do: true
  def api_error?(_engineer), do: false

  # A tool that ran proves the work of a session with no known state, also a subagent's tool (conductor#764).
  defp state(%Engineer{hook: nil} = engineer, %EngineerHook{hook: "PostToolUse"} = hook),
    do: ran(engineer, hook)

  # Any other hook of a subagent changes no state.
  defp state(engineer, %EngineerHook{agent_id: agent}) when is_binary(agent), do: engineer

  defp state(engineer, %EngineerHook{hook: "UserPromptSubmit"} = hook),
    do:
      put(engineer, hook,
        text: nil,
        from: hook.from,
        list: hook.list,
        jobs: 0,
        logged_out: false
      )

  defp state(engineer, %EngineerHook{hook: "Stop"} = hook),
    do: put(engineer, hook, text: hook.text, jobs: hook.jobs || engineer.jobs)

  defp state(engineer, %EngineerHook{hook: "StopFailure", error: error} = hook)
       when error in @login_errors,
       do: put(engineer, hook, text: hook.text, logged_out: true)

  # Any other API error (conductor#746).
  defp state(engineer, %EngineerHook{hook: "StopFailure"} = hook),
    do: put(engineer, hook, text: failed(hook), logged_out: false)

  # A later notice of an open dialog keeps the dialog's start (conductor#536).
  defp state(
         %Engineer{hook: open} = engineer,
         %EngineerHook{hook: "Notification", notification: "permission_prompt"}
       )
       when open in @asking,
       do: engineer

  defp state(
         engineer,
         %EngineerHook{hook: "Notification", notification: "permission_prompt"} = hook
       ),
       do: put(engineer, hook, text: hook.text)

  defp state(engineer, %EngineerHook{hook: "PreToolUse", tool: "AskUserQuestion"} = hook),
    do: put(engineer, hook, text: hook.text)

  defp state(%Engineer{hook: open} = engineer, %EngineerHook{hook: "PostToolUse"} = hook)
       when open in @asking,
       do: ran(engineer, hook)

  defp state(engineer, %EngineerHook{hook: "PostToolUse", background?: true}),
    do: %{engineer | jobs: engineer.jobs + 1}

  defp state(engineer, _hook), do: engineer

  # The session works from the end of the tool of `hook`, for no known sender.
  defp ran(engineer, hook),
    do: put(engineer, hook, text: nil, from: nil, list: nil, jobs: jobs(engineer, hook))

  # The text of a turn that ended on an API error: the error, then the last message of the session.
  defp failed(%EngineerHook{error: error, text: text}) do
    ["The turn ended on the error #{error || "unknown"}.", text]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  # The jobs of the session after a tool's end: one more for a Bash call of the main agent in the background.
  defp jobs(engineer, %EngineerHook{background?: true, agent_id: nil}), do: engineer.jobs + 1
  defp jobs(engineer, _hook), do: engineer.jobs

  # The kind of a hook for the refusal that the session is stuck on (conductor#512).
  defp kind(%EngineerHook{hook: "PermissionDenied", refusal: %{}}), do: :refusal
  defp kind(%EngineerHook{hook: "Stop", agent_id: nil}), do: :turn_end
  defp kind(%EngineerHook{hook: "Notification", notification: "idle_prompt"}), do: :idle_notice
  defp kind(_hook), do: :other

  # The refusal that the session is stuck on after `hook`: the call of a new refusal, stamped with the time of its hook;
  # the one before while the session stays stuck; nil once it moved past.
  defp refused(nil, _engineer, _hook), do: nil

  defp refused(
         _stuck,
         _engineer,
         %EngineerHook{hook: "PermissionDenied", refusal: %{} = refusal} = hook
       ),
       do: %{refusal | at: hook.at && DateTime.to_unix(hook.at)}

  defp refused(_stuck, engineer, _hook), do: engineer.refused

  defp put(engineer, hook, fields),
    do: struct!(engineer, [hook: hook.hook, at: hook.at] ++ fields)

  # The TechLead's state has the key `tech-lead`, as its entries of the Action log (conductor#275).
  defp card(:tech_lead), do: "tech-lead"
  defp card(card), do: card
end
