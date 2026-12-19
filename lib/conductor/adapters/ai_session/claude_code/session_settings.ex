defmodule Conductor.Adapters.AISession.ClaudeCode.SessionSettings do
  @moduledoc """
  Writes the tool policy into the settings of one Claude Code session: the file `.claude/settings.local.json` of the
  session's folder (guides/architecture/tool-policy.md, section 2; conductor#72). The file holds:

  - `permissions.deny`: the deny rules of the policy, as Claude Code's patterns. They refuse a command when the hook
    breaks or the API does not answer, and they refuse it even when the hook allows it.
  - `permissions.allow`, for an Engineer only: the push of its own branch, `engineer/<n>-...` (`own_push/1`,
    conductor#506). Claude Code runs it with no prompt and asks its auto mode classifier nothing, so no push of the
    Card waits on the Owner. A deny rule still wins over it, so a push to master stays refused. It is the only allow
    rule that Conductor writes: the Owner refused any broader one as a security risk (guides/architecture/tool-policy.md,
    section 2).
  - `hooks.PreToolUse`: the hook that asks the API before each tool call, for every tool.
  - `hooks.PermissionDenied`, for an Engineer only: the hook that reports each refusal of Claude Code's auto mode
    classifier to the API, so the TechLead gets a Wait (conductor#222).
  - `hooks.StopFailure`, for an Engineer only: the hook that sends each turn that ends on an error to the API, so a
    lost login stops the Card with `logged-out` (conductor#564).
  - `hooks.UserPromptSubmit`: the hook that sends each prompt to the API, which starts a turn of the session
    (conductor#121). The TechLead's sends each line of its chat, so the Owner grants in plain words.
  - `hooks.Stop`, `hooks.PostToolUse` and `hooks.Notification`: the hooks that send the end of each turn, each tool
    output and each notice to the API, for the scan of secrets (conductor#226) and for the state of the session
    (conductor#121).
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

  alias Conductor.Adapters.AISession.ClaudeCode.SessionUser
  alias Conductor.Adapters.AISession.ClaudeCode.Settings

  @file_name ".claude/settings.local.json"
  @exclude ".git/info/exclude"

  @typedoc """
  What the settings hold: the deny patterns, the allow patterns, the command of each hook by its Claude Code event name, and the other
  values of the session's Role by their Claude Code key.
  """
  @type policy :: %{
          deny: [String.t()],
          allow: [String.t()],
          hooks: %{String.t() => String.t()},
          values: map()
        }

  @doc """
  The allow patterns of the Engineer of `card` (`<repo>#<n>`): the push of its own branch prefix `engineer/<n>-`, with
  or without `-u`, and nothing more (conductor#506). Claude Code checks each simple command of a chained line on its
  own, so a pattern covers no command after `&&`, `;` or `|`.
  """
  @spec own_push(String.t()) :: [String.t()]
  def own_push(card) do
    [_repo, number] = String.split(card, "#")

    for flags <- ["", "-u "],
        do: "Bash(git push #{flags}origin engineer/#{number}-*)"
  end

  @doc """
  Writes `policy` into the settings of the session folder `dir`, as `user`: the Linux user of Conductor
  for the TechLead, the Card's for an Engineer (conductor#107).
  """
  @spec write(Path.t(), policy(), SessionUser.t()) :: :ok | {:error, term()}
  def write(dir, %{deny: deny, allow: allow, hooks: hooks, values: values}, user) do
    path = Path.join(dir, @file_name)

    with {:ok, %{} = settings, mode} <- Settings.read(path, user),
         merged = Map.merge(put_policy(settings, deny, allow, hooks), values),
         :ok <- Settings.write(path, merged, mode, user),
         do: exclude(dir, user)
  end

  defp put_policy(settings, deny, allow, hooks) do
    permissions =
      settings
      |> Map.get("permissions", %{})
      |> Map.put("deny", deny)
      |> put_allow(allow)

    ours =
      Map.new(hooks, fn {event, command} ->
        {event, [%{"matcher" => "*", "hooks" => [hook(command)]}]}
      end)

    settings
    |> Map.put("permissions", permissions)
    |> Map.put("hooks", Map.merge(Map.get(settings, "hooks", %{}), ours))
  end

  # Adds the allow patterns `allow` to those of the file, which the session approved; it keeps each of them.
  defp put_allow(permissions, []), do: permissions

  defp put_allow(permissions, allow),
    do: Map.put(permissions, "allow", Enum.uniq(Map.get(permissions, "allow", []) ++ allow))

  # Claude Code stops the hook after `timeout` seconds; the hook gives up on the API before that.
  defp hook(command), do: %{"type" => "command", "command" => command, "timeout" => 5}

  # The path is the session folder of config and a Card's repo and number, never other text of a request.
  defp exclude(dir, user) do
    exclude = Path.join(dir, @exclude)

    if SessionUser.dir?(user, Path.join(dir, ".git")), do: add_line(exclude, user), else: :ok
  end

  # Adds the line of the settings file to the git exclude file `exclude`, unless the file holds it.
  defp add_line(exclude, user) do
    case SessionUser.read(user, exclude) do
      {:ok, text} -> if excluded?(text), do: :ok, else: append(user, exclude, text)
      {:error, :enoent} -> append(user, exclude, "")
      error -> error
    end
  end

  defp excluded?(text), do: String.contains?(text, @file_name)

  defp append(user, exclude, text),
    do: SessionUser.write(user, exclude, text <> "\n#{@file_name}\n", 0o644)
end
