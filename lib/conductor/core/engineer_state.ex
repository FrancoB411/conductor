defmodule Conductor.Core.EngineerState do
  @moduledoc """
  The rules that give the state of an AI session from its hooks (conductor#121; guides/architecture/loop-and-state.md,
  section 3): working, idle, or asking the Owner in a dialog. The functions are pure: the StateKeeper keeps the state
  of each session, an `Engineer`, and gives each new `EngineerHook` Fact to `next/2` in the order of their sequence
  numbers.

  - `UserPromptSubmit` starts a turn: the session works, and the state names the sender of the prompt.
  - `Stop` ends a turn: the session is idle, between turns, and the state holds its last message.
  - A dialog opens at a `Notification` of a permission dialog (`permission_prompt`), and at the `PreToolUse` of an
    `AskUserQuestion` dialog: the session asks.
  - A dialog closes only at `UserPromptSubmit`, or at the `PostToolUse` of the main agent: the Owner answered, and the
    tool ran.
  - A hook of a subagent (its input has an `agent_id`) changes no state. So the end of a subagent's tool never closes a
    dialog of the main agent.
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
  - Every other hook, such as a `PreToolUse` of another tool, a `PostToolUse` while no dialog is open, or a
    `Notification` of an idle prompt, changes no state. So a tool call never hides the sender of the prompt before it.

  Each hook counts in `seq`, also one that changes no state.
  """

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Core.Stops.Known

  @asking ~w(Notification PreToolUse)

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

  @doc "True when the session of `engineer` ended its turn and waits for a prompt: the state of `Stop`."
  @spec between_turns?(Engineer.t() | nil) :: boolean()
  def between_turns?(%Engineer{hook: "Stop"}), do: true
  def between_turns?(_engineer), do: false

  # A subagent's hook changes no state.
  defp state(engineer, %EngineerHook{agent_id: agent}) when is_binary(agent), do: engineer

  defp state(engineer, %EngineerHook{hook: "UserPromptSubmit"} = hook),
    do:
      put(engineer, hook,
        text: nil,
        from: hook.from,
        list: hook.list,
        jobs: 0
      )

  defp state(engineer, %EngineerHook{hook: "Stop"} = hook),
    do: put(engineer, hook, text: hook.text, jobs: hook.jobs || engineer.jobs)

  defp state(
         engineer,
         %EngineerHook{hook: "Notification", notification: "permission_prompt"} = hook
       ),
       do: put(engineer, hook, text: hook.text)

  defp state(engineer, %EngineerHook{hook: "PreToolUse", tool: "AskUserQuestion"} = hook),
    do: put(engineer, hook, text: hook.text)

  defp state(%Engineer{hook: open} = engineer, %EngineerHook{hook: "PostToolUse"} = hook)
       when open in @asking,
       do: put(engineer, hook, text: nil, from: nil, list: nil, jobs: jobs(engineer, hook))

  defp state(engineer, %EngineerHook{hook: "PostToolUse", background?: true}),
    do: %{engineer | jobs: engineer.jobs + 1}

  defp state(engineer, _hook), do: engineer

  # The jobs of the session after a tool's end: one more for a Bash call in the background.
  defp jobs(engineer, %EngineerHook{background?: true}), do: engineer.jobs + 1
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
