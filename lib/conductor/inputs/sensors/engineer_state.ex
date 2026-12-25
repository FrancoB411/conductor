defmodule Conductor.Inputs.Sensors.EngineerState do
  @moduledoc """
  The EngineerState Sensor (conductor#121; guides/architecture/loop-and-state.md, section 3): a push Sensor that only
  the API calls. The hook script of each AI session sends each hook of the session to the API, with the session's
  token: the Engineer's for a Card, the TechLead's for `:tech_lead`. `Conductor.Inputs.API.HookRoute` hands each one
  here, and the Sensor sends one `EngineerHook` Fact to the StateKeeper. It reads the real dialog of the session from
  the hooks, with no state file.

  It takes the time from the Clock: the StateKeeper stamps each Fact with the time of its last `Clock` Fact as it
  records it. Never the time of the Engineer's machine or of its hook. Before the first `Clock` Fact it records
  nothing. From the hook input of Claude Code it keeps the hook's name, the id of the session (`session_id`,
  conductor#764), the subagent that ran it (`agent_id`), the tool, the type of a `Notification`, what the session said
  (its last message at `Stop` and at `StopFailure`, the message of a `Notification`, the first question of an `AskUserQuestion`
  dialog), the error of a `StopFailure`, which ends a turn on an error such as a lost login (conductor#564), and the
  sender of a prompt, as the one rule `Conductor.Core.EngineerState.from/2` names it (conductor#524). It keeps no tool input and no tool output (file
  contents, command output, secrets), but two counts of background jobs (conductor#492): whether a Bash call runs in
  the background (`run_in_background`), and at `Stop` the number of background tasks that still run
  (`background_tasks`). Of a `PermissionDenied` hook, which reports that the AI Coding Tool's own guard refused a tool
  call (conductor#222, conductor#512), it keeps the refused call as a `Refusal`: the tool, the command of a `Bash` call
  (else the tool and its input as JSON), the Engineer's description of the call and the reason of the guard.

  **Bound:** the Sensor keeps nothing. The StateKeeper keeps one state for each running session, the newest
  (`StateKeeper.StopRecorder`); the `SessionEnd` Fact of a Card removes it, and an `Engineers` Fact removes the state of
  each session that no longer runs.
  """

  alias Conductor.Core
  alias Conductor.Core.Facts.EngineerHook
  alias Conductor.Core.Facts.Refusal
  alias Conductor.Core.ToDo
  alias Conductor.Runtime.StateKeeper

  @doc """
  Records the hook of Claude Code whose input is `input` for `session`, a Card or `:tech_lead`, at the time of the
  last Clock Fact. Gives the Fact with its time and its sequence number; `:ignored` for an input with no hook name,
  `:no_time` before the first Clock Fact; and `:late` for a hook of an older session of the Card, which changes nothing
  (conductor#764).
  """
  @spec record(EngineerHook.session(), map()) ::
          {:ok, EngineerHook.t()} | :ignored | :no_time | :late
  def record(session, input) do
    case fact(session, input) do
      nil ->
        :ignored

      fact ->
        StateKeeper.record_hook(%{
          fact
          | session_id: string(input["session_id"]),
            refusal: refusal(session, fact.hook, input)
        })
    end
  end

  @doc """
  The sender of the prompt of the hook `hook` with the hook input `input`, by the one rule
  `Conductor.Core.EngineerState.from/2` (conductor#524), for the API, which calls no Core module:
  `Conductor.Inputs.API.OwnerLine` hands only an Owner line of the TechLead's chat to the grant reader.
  """
  @spec from(String.t(), map()) :: Core.EngineerState.sender() | nil
  defdelegate from(hook, input), to: Core.EngineerState

  # The `EngineerHook` Fact of the hook input `input` of Claude Code for `session`, with no time yet: the StateKeeper
  # stamps it. Nil for an input with no hook name.
  defp fact(session, %{"hook_event_name" => hook} = input) when is_binary(hook),
    do: %EngineerHook{
      session: session,
      hook: hook,
      agent_id: string(input["agent_id"]),
      tool: string(input["tool_name"]),
      notification: string(input["notification_type"]),
      text: text(hook, input),
      from: Core.EngineerState.from(hook, input),
      list: list(hook, input),
      background?: background?(hook, input),
      jobs: jobs(hook, input),
      error: error(hook, input)
    }

  defp fact(_session, _input), do: nil

  defp text("Stop", input), do: string(input["last_assistant_message"])
  defp text("StopFailure", input), do: string(input["last_assistant_message"])
  defp text("Notification", input), do: string(input["message"])

  defp text("PreToolUse", %{"tool_input" => %{"questions" => [%{"question" => question} | _more]}}),
       do: string(question)

  defp text(_hook, _input), do: nil

  defp list("UserPromptSubmit", %{"prompt" => prompt}) when is_binary(prompt),
    do: ToDo.fingerprint_in(prompt)

  defp list(_hook, _input), do: nil

  # True for the end of a Bash call that runs in the background (conductor#492). A subagent's hook changes no state
  # (`Conductor.Core.EngineerState`), so only a job of the main agent counts.
  defp background?("PostToolUse", %{
         "tool_name" => "Bash",
         "tool_input" => %{"run_in_background" => true}
       }),
       do: true

  defp background?(_hook, _input), do: false

  # The error that ended a turn, such as `authentication_failed` for a lost login (conductor#564); nil for every other
  # hook.
  defp error("StopFailure", input), do: string(input["error"])
  defp error(_hook, _input), do: nil

  # The background tasks that still run at the end of a turn; nil for an input with no list.
  defp jobs("Stop", %{"background_tasks" => tasks}) when is_list(tasks), do: length(tasks)
  defp jobs(_hook, _input), do: nil

  # The call that the guard refused, of a PermissionDenied hook with a tool and a reason; else nil. The StateKeeper
  # stamps its time with the time of the hook.
  defp refusal(session, "PermissionDenied", %{"tool_name" => tool, "reason" => reason} = input)
       when is_binary(tool) and is_binary(reason) do
    tool_input = tool_input(input)

    %Refusal{
      card: session,
      tool: tool,
      command: command(tool, tool_input),
      description: string(tool_input["description"]),
      reason: reason
    }
  end

  defp refusal(_session, _hook, _input), do: nil

  defp tool_input(%{"tool_input" => %{} = tool_input}), do: tool_input
  defp tool_input(_input), do: %{}

  defp command("Bash", %{"command" => command}) when is_binary(command), do: command
  defp command(tool, tool_input), do: "#{tool} #{Jason.encode!(tool_input)}"

  defp string(text) when is_binary(text), do: text
  defp string(_other), do: nil
end
