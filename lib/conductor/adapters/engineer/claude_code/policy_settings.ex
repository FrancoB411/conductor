defmodule Conductor.Adapters.Engineer.ClaudeCode.PolicySettings do
  @moduledoc """
  Turns the tool policy into the settings of one Claude Code session (guides/architecture/tool-policy.md, section 2;
  conductor#72), and has `ClaudeCode.SessionSettings` write them:

  - the deny rules of the Authorizer policy for the session's Role, as Claude Code's patterns, but those that a live
    grant lifts; and for an Engineer, a deny of each edit of a locked file that its Card does not name (conductor#126);
  - the hook (`ClaudeCode.Hook`) before each tool call; for the TechLead at each line of its chat and at the start of
    its session, which gives the session the Checks it can run again (conductor#204); for an Engineer at the start of
    its session, which has the API write its settings again (conductor#126), and after each refusal of Claude Code's own guard, the auto mode classifier (conductor#222); and for both Roles at the end of each
    turn and after each tool call, so the API scans each reply and tool output for secrets and session paths
    (conductor#226). The hook reads the session's token file and sends to the API;
  - for an Engineer, prompt suggestions off (conductor#223). The TechLead's suggestions stay as Claude Code sets them:
    the Owner decides them.

  The session of a Card's Engineer (Account `card-<repo>-<n>`) is its clone, `<folder>/<repo>-<n>`. The TechLead's is
  the folder `<folder>/tech-lead`: its settings file must not reach the Owner's own session, so the TechLead runs in a
  folder of its own.
  """

  alias Conductor.Adapters.Engineer.ClaudeCode.Hook
  alias Conductor.Adapters.Engineer.ClaudeCode.SessionSettings
  alias Conductor.Adapters.Engineer.ClaudeCode.Settings
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "The Account of the Engineer of `card` (`<repo>#<n>`)."
  @spec account(String.t()) :: String.t()
  def account(card), do: Scope.for_engineer(card).account

  @doc """
  Writes the settings of the session of `account`, with the deny rules `lifted` left out and an edit of each locked
  file of `locked` denied, by `config`.
  """
  @spec write(String.t(), [String.t()], [String.t()], keyword()) :: :ok | {:error, term()}
  def write(account, lifted, locked, config) do
    {role, name} = session_of(account)

    with {:ok, script} <- Hook.install(config) do
      hooks =
        Map.new(hooks(role), fn {event, route} ->
          {event, Hook.command(script, route, Conductor.Tokens.file(name), config)}
        end)

      SessionSettings.write(Path.join(Keyword.fetch!(config, :folder), name), %{
        deny: deny(role, lifted) ++ locked(locked),
        hooks: hooks,
        values: values(role)
      })
    end
  end

  @doc """
  The command prefixes that the settings of the session of `account` allow with no prompt, by `config`: each
  `Bash(<prefix>*)` or `Bash(<prefix>:*)` of `permissions.allow` in the session's `.claude/settings.json` and
  `.claude/settings.local.json`. The Stop hook of the TechLead refuses a reply that hands the Owner such a command
  (conductor#226). A file that is missing or not JSON allows nothing.
  """
  @spec allowed_commands(String.t(), keyword()) :: [String.t()]
  def allowed_commands(account, config) do
    {_role, name} = session_of(account)
    dir = Path.join([Keyword.fetch!(config, :folder), name, ".claude"])

    for file <- ["settings.json", "settings.local.json"],
        {:ok, %{"permissions" => %{"allow" => [_ | _] = allow}}, _mode} <- [
          Settings.read(Path.join(dir, file))
        ],
        "Bash(" <> rule <- allow,
        prefix =
          rule
          |> String.trim_trailing(")")
          |> String.trim_trailing("*")
          |> String.trim_trailing(":"),
        prefix != "",
        uniq: true,
        do: prefix
  end

  # The Claude Code patterns of the deny rules of `role`, but those of the rules `lifted`.
  defp deny(role, lifted) do
    for rule <- Authorizer.deny_rules(role),
        Atom.to_string(rule.id) not in lifted,
        pattern <- rule.settings,
        do: pattern
  end

  # The Claude Code patterns that deny each edit of the locked files `files`, in any folder of the clone
  # (conductor#126).
  defp locked(files),
    do: for(file <- files, tool <- ["Edit", "Write", "MultiEdit"], do: "#{tool}(**/#{file})")

  # The Role and the folder name of the session of `account`; its token file has the same name.
  defp session_of(account) do
    if account == Scope.tech_lead_account(),
      do: {:tech_lead, "tech-lead"},
      else: {:engineer, String.replace_prefix(account, "card-", "")}
  end

  # The hooks of each Role's session: the Claude Code event and the route of the API.
  # Each Role's session also sends each reply (Stop) and each tool output (PostToolUse) to the scan of secrets and
  # session paths (conductor#226).
  defp hooks(:tech_lead),
    do: [
      {"PreToolUse", "pre_tool_use"},
      {"UserPromptSubmit", "user_prompt_submit"},
      {"SessionStart", "session_start"},
      {"Stop", "stop"},
      {"PostToolUse", "post_tool_use"}
    ]

  # An Engineer also reports each refusal of the AI Coding Tool's own guard, its auto mode classifier, which no setting
  # of Conductor lifts (conductor#222).
  # Each session start, also after a restart and a `/clear`, has the API write the settings with the live grants of the
  # Account and the locked files of its Card (conductor#126).
  defp hooks(:engineer),
    do: [
      {"PreToolUse", "pre_tool_use"},
      {"SessionStart", "session_start"},
      {"PermissionDenied", "permission_denied"},
      {"Stop", "stop"},
      {"PostToolUse", "post_tool_use"}
    ]

  # The other settings of each Role's session, by their Claude Code key.
  defp values(:tech_lead), do: %{}
  defp values(:engineer), do: %{"promptSuggestionEnabled" => false}
end
