defmodule Conductor.Adapters.AISession.ClaudeCode.PolicySettings do
  @moduledoc """
  Turns the tool policy into the settings of one Claude Code session (guides/architecture/tool-policy.md, section 2;
  conductor#72), and has `ClaudeCode.SessionSettings` write them:

  - the deny rules of the Authorizer policy for the session's Role, as Claude Code's patterns, but those that a live
    grant lifts; and for an Engineer, a deny of each edit of a locked file that its Card does not name (conductor#126);
  - the hook (`ClaudeCode.Hook`) before each tool call; for the TechLead at each line of its chat and at the start of
    its session, which gives the session the Checks it can run again (conductor#204); for an Engineer at the start of
    its session, which has the API write its settings again (conductor#126), and after each refusal of Claude Code's
    own guard, the auto mode classifier (conductor#222), and at each prompt; and for both Roles at the end of each turn
    and after each tool call, so the API scans each reply and tool output for secrets and session paths (conductor#226),
    and at each notice, such as a permission dialog. The API hands each hook of both Roles to the EngineerState Sensor,
    which keeps the state of the session: working, idle or asking (conductor#121). The hook reads the session's token
    file and sends to the API;
  - for the TechLead, the `conductor` MCP server, so it sends Conductor's Commands and Queries as tools with its token,
    as its hooks send theirs (`conductor_server/1`, conductor#311). An Engineer gets the same server from its Card's
    home (`ClaudeCode.CardHome`, conductor#341), with the Engineer token of its Card;
  - for an Engineer, the one allow rule of the push of its own branch (`SessionSettings.own_push/1`, conductor#506);
  - for an Engineer, prompt suggestions off (conductor#223). The TechLead's suggestions stay as Claude Code sets them:
    the Owner decides them.

  The session of a Card's Engineer (`card-<repo>-<n>`) is its clone, and the Card's Linux user writes its
  settings: `ClaudeCode` gives the place of the session (conductor#107). The TechLead's is the folder
  `<folder>/tech-lead`: its settings file must not reach the Owner's own session, so the TechLead runs in a folder of
  its own, as the Linux user of Conductor.
  """

  alias Conductor.Adapters.AISession.ClaudeCode.Hook
  alias Conductor.Adapters.AISession.ClaudeCode.SessionSettings
  alias Conductor.Authorizer

  @typedoc """
  The place of a session: its folder, the hook script and the token file that its hooks name, and the Linux user who
  writes its settings.
  """
  @type session :: %{
          dir: Path.t(),
          script: Path.t(),
          token_file: Path.t(),
          user: :conductor | {:card, String.t()}
        }

  @doc """
  The place of the TechLead's session, all of the Linux user of Conductor: the folder `<folder>/tech-lead`, the hook
  script that `Hook.install/2` copies beside the clones, and the token file `tech-lead`.
  """
  @spec tech_lead_session(keyword()) :: {:ok, session()} | {:error, term()}
  def tech_lead_session(config) do
    with {:ok, script} <- Hook.install(config) do
      {:ok,
       %{
         dir: Path.join(Keyword.fetch!(config, :folder), "tech-lead"),
         script: script,
         token_file: Conductor.Tokens.tech_lead_file(),
         user: :conductor
       }}
    end
  end

  @doc """
  Writes the MCP config of the TechLead's `conductor` server by `config`, and gives the `claude` flags that load it
  (`ClaudeCode.Hook`, conductor#311): the server reaches the API with the TechLead token, as its hooks do.
  """
  @spec conductor_server(keyword()) :: {:ok, [String.t()]} | {:error, term()}
  defdelegate conductor_server(config), to: Hook

  @doc """
  Writes the settings of `session` (`:tech_lead`, or the Card of an Engineer) at its place `place`, with the deny rules
  `lifted` left out and an edit of each locked file of `locked` denied, by `config`.
  """
  @spec write(:tech_lead | String.t(), [String.t()], [String.t()], keyword(), session()) ::
          :ok | {:error, term()}
  def write(session, lifted, locked, config, place) do
    role = if session == :tech_lead, do: :tech_lead, else: :engineer

    hooks =
      Map.new(hooks(role), fn {event, route} ->
        {event, Hook.command(place.script, route, place.token_file, config)}
      end)

    SessionSettings.write(
      place.dir,
      %{
        deny: deny(role, lifted) ++ locked(locked),
        allow: allow(session),
        hooks: hooks,
        values: values(role)
      },
      place.user
    )
  end

  # The Claude Code patterns of the deny rules of `role`, but those of the rules `lifted`.
  defp deny(role, lifted) do
    for rule <- Authorizer.deny_rules(role),
        Atom.to_string(rule.id) not in lifted,
        pattern <- rule.settings,
        do: pattern
  end

  # The allow patterns of `session`: none for the TechLead, the push of its own branch for an Engineer (conductor#506).
  defp allow(:tech_lead), do: []
  defp allow(card), do: SessionSettings.own_push(card)

  # The Claude Code patterns that deny each edit of the locked files `files`, in any folder of the clone
  # (conductor#126).
  defp locked(files),
    do: for(file <- files, tool <- ["Edit", "Write", "MultiEdit"], do: "#{tool}(**/#{file})")

  # The hooks of each Role's session: the Claude Code event and the route of the API.
  # Each Role's session also sends each reply (Stop) and each tool output (PostToolUse) to the scan of secrets and
  # session paths (conductor#226), and each notice (Notification) for the state of the session (conductor#121).
  defp hooks(:tech_lead),
    do: [
      {"PreToolUse", "pre_tool_use"},
      {"UserPromptSubmit", "user_prompt_submit"},
      {"SessionStart", "session_start"},
      {"SubagentStart", "subagent_start"},
      {"Stop", "stop"},
      {"PostToolUse", "post_tool_use"},
      {"Notification", "notification"}
    ]

  # An Engineer also reports each refusal of the AI Coding Tool's own guard, its auto mode classifier, which no setting
  # of Conductor lifts (conductor#222), and each turn that ends on an error, such as a lost login (conductor#564).
  # Each session start, also after a restart and a `/clear`, has the API write the settings with the live grants of the
  # Account and the locked files of its Card (conductor#126). Each prompt starts a turn of the session (conductor#121).
  defp hooks(:engineer),
    do: [
      {"PreToolUse", "pre_tool_use"},
      {"SessionStart", "session_start"},
      {"SubagentStart", "subagent_start"},
      {"PermissionDenied", "permission_denied"},
      {"Stop", "stop"},
      {"StopFailure", "stop_failure"},
      {"PostToolUse", "post_tool_use"},
      {"UserPromptSubmit", "user_prompt_submit"},
      {"Notification", "notification"}
    ]

  # The other settings of each Role's session, by their Claude Code key.
  defp values(:tech_lead), do: %{}
  defp values(:engineer), do: %{"promptSuggestionEnabled" => false}
end
