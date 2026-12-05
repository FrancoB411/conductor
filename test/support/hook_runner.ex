defmodule Conductor.HookRunner do
  @moduledoc """
  Runs one hook of the state line (conductor#53) as Claude Code does: its command in `sh`, with the hook input as JSON
  on its standard input. The tests of the hooks and of the Engineers Sensor use it.
  """

  @doc """
  Runs the hook `event` of the settings `hooks` (the `hooks` map of a settings file) with `input`, as Claude Code does:
  only when its matcher, if it has one, matches the `notification_type` of a `Notification` or the `tool_name` of a
  tool hook.
  """
  @spec run(map(), String.t(), map()) :: :ok
  def run(hooks, event, input) do
    [%{"hooks" => [%{"command" => command}]} = hook] = hooks[event]

    if matches?(hook["matcher"], input) do
      {_out, 0} =
        System.cmd("sh", ["-c", ~S(printf '%s' "$1" | sh -c "$0"), command, Jason.encode!(input)])
    end

    :ok
  end

  defp matches?(nil, _input), do: true

  defp matches?(matcher, input),
    do: (input["notification_type"] || input["tool_name"]) =~ ~r/\A(#{matcher})\z/
end
