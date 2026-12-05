defmodule Conductor.Adapters.Engineer.ClaudeCode.SessionSettings do
  @moduledoc """
  Writes the tool policy into the settings of one Claude Code session: the file `.claude/settings.local.json` of the
  session's folder (guides/architecture/tool-policy.md, section 2; conductor#72). The file holds:

  - `permissions.deny`: the deny rules of the policy, as Claude Code's patterns. They refuse a command when the hook
    breaks or the API does not answer, and they refuse it even when the hook allows it.
  - `hooks.PreToolUse`: the hook that asks the API before each tool call, for every tool.
  - `hooks.PermissionDenied`, for an Engineer only: the hook that reports each refusal of Claude Code's auto mode
    classifier to the API, so the TechLead gets a Wait (conductor#222).
  - `hooks.UserPromptSubmit`, for the TechLead only: the hook that sends each line of its chat to the API, so the
    Owner grants in plain words.
  - `promptSuggestionEnabled: false`, for an Engineer only: Claude Code puts no suggested prompt in the Engineer's
    input box, so a stray Enter sends no text that the Engineer did not get (conductor#223).

  Claude Code reads this file again when it changes, while the session runs; it reads a file of `--settings` only at
  its start. So a grant that lifts a rule takes effect in the running session (docs/decisions/0034-tool-policy-build.md).

  It keeps every other value of the file, such as the permissions that the session approved, and writes the file
  through a temporary file and a rename. In a git clone it adds the file to `.git/info/exclude`, so no commit of the
  Engineer holds it.

  **Bound:** one settings file of a few KB in each session folder, and one line in the clone's `.git/info/exclude`,
  written once. The files of the Engineers are in their clones (`ClaudeCode.Clone` states the bound of the clones)
  (guides/architecture/capacity.md).

  **Remover:** the removal of the clone, at the Stop of the Engineer. The TechLead's file stays: one file.
  """

  alias Conductor.Adapters.Engineer.ClaudeCode.Settings

  @file_name ".claude/settings.local.json"
  @exclude ".git/info/exclude"

  @typedoc """
  What the settings hold: the deny patterns, the command of each hook by its Claude Code event name, and the other
  values of the session's Role by their Claude Code key.
  """
  @type policy :: %{deny: [String.t()], hooks: %{String.t() => String.t()}, values: map()}

  @doc "Writes `policy` into the settings of the session folder `dir`."
  @spec write(Path.t(), policy()) :: :ok | {:error, term()}
  # The folder comes from the app's config and a Card's repo and number, never from other text of a request.
  # sobelow_skip ["Traversal.FileModule"]
  def write(dir, %{deny: deny, hooks: hooks, values: values}) do
    path = Path.join(dir, @file_name)

    with :ok <- File.mkdir_p(Path.dirname(path)),
         {:ok, %{} = settings, mode} <- Settings.read(path),
         :ok <- Settings.write(path, Map.merge(put_policy(settings, deny, hooks), values), mode),
         do: exclude(dir)
  end

  defp put_policy(settings, deny, hooks) do
    permissions = settings |> Map.get("permissions", %{}) |> Map.put("deny", deny)

    ours =
      Map.new(hooks, fn {event, command} ->
        {event, [%{"matcher" => "*", "hooks" => [hook(command)]}]}
      end)

    settings
    |> Map.put("permissions", permissions)
    |> Map.put("hooks", Map.merge(Map.get(settings, "hooks", %{}), ours))
  end

  # Claude Code stops the hook after `timeout` seconds; the hook gives up on the API before that.
  defp hook(command), do: %{"type" => "command", "command" => command, "timeout" => 5}

  # The path is the session folder of config and a Card's repo and number, never other text of a request.
  # sobelow_skip ["Traversal.FileModule"]
  defp exclude(dir) do
    exclude = Path.join(dir, @exclude)

    cond do
      not File.dir?(Path.join(dir, ".git")) -> :ok
      excluded?(File.read(exclude)) -> :ok
      true -> with :ok <- File.mkdir_p(Path.dirname(exclude)), do: append(exclude)
    end
  end

  defp excluded?({:ok, text}), do: String.contains?(text, @file_name)
  defp excluded?({:error, _none}), do: false

  # sobelow_skip ["Traversal.FileModule"]
  defp append(exclude), do: File.write(exclude, "\n#{@file_name}\n", [:append])
end
