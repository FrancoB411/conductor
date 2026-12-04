defmodule Conductor.Authorizer.ToolPolicy do
  @moduledoc """
  The deny rules of the tool policy: the commands that the TechLead and an Engineer may not run
  (guides/architecture/tool-policy.md; docs/decisions/0020-tool-policy.md). The action `:run_command` of
  `Conductor.Authorizer.Policy` names each rule as one `deny refused_by: <rule>`; this module holds what each rule
  matches, and its `use` line.

  Each rule has:

  - `id`: its name.
  - `use`: one line that names the tool that does the job and how to call it, or why the policy refuses the command.
    The hook prints it, so the session calls the named tool next.
  - `settings`: the deny rules of Claude Code that refuse the same command when the hook breaks. A rule whose command
    Claude Code's patterns cannot name has none, and only the hook refuses it.
  - `grant`: the words of an Owner's grant line that name the rule, or nil when no grant lifts it.

  A command is a tool call of the session: `%{tool: name, input: map, card: card | nil, labels: [label]}`. The card is
  the Card that the call names (`<repo>#<n>`), and the labels are that Card's labels, as the StateKeeper holds them.
  """

  @typedoc "One tool call of a session."
  @type call :: %{
          tool: String.t(),
          input: map(),
          card: String.t() | nil,
          labels: [String.t()]
        }

  @typedoc "One deny rule."
  @type rule :: %{id: atom(), use: String.t(), settings: [String.t()], grant: Regex.t() | nil}

  @label_removals ["remove_label", "replace_labels", "clear_labels"]
  @file_tools ["Edit", "Write", "MultiEdit", "NotebookEdit"]
  @settings_file ~r{(^|/)\.claude/settings\.local\.json\z}

  @rules [
    %{
      id: :push_master,
      use:
        "use ~/projects/dendral-platform/scripts/push-note.sh: it pushes a note to master for you. A Card's code " <>
          "goes to master only through its pull request: push your branch and open the pull request.",
      settings: ["Bash(git push *master*)", "Bash(git -C * push *master*)"],
      grant: ~r/\bpush\b.*\bmaster\b/i
    },
    %{
      id: :edit_agents_md,
      use:
        "AGENTS.md holds links only: put the text in a guide (guides/), in a module's docs, or in the decision log " <>
          "(docs/decisions/), then go on with the Card.",
      settings: ["Edit(**/AGENTS.md)", "Write(**/AGENTS.md)"],
      grant: ~r/\b(edit|write|change)\b.*\bAGENTS\.md\b/i
    },
    %{
      id: :remove_irreversible,
      use:
        "only the Owner removes the label Irreversible: ask the Owner to write \"remove Irreversible from <repo>#<n>\" " <>
          "in the TechLead's chat. To change another label of the Card, add it with add_labels.",
      settings: [],
      grant: ~r/\bremove\b.*\bIrreversible\b/i
    },
    # shortcut: [sc-748420fc] every session runs as the Linux user of Conductor and can read every token file, so the
    # rule refuses each command that names the hook script, the token folder or the route of the chat; the upgrade
    # path is a Linux user for each Card, which cannot read the TechLead's token, conductor#107
    %{
      id: :forge_owner_line,
      use:
        "only the hooks of Claude Code send to /api/hooks, read the token files or run the hook script, and only the " <>
          "Owner grants: ask the Owner for the grant in the TechLead's chat.",
      settings: [
        "Bash(*api/hooks/*)",
        "Bash(*api/commands/grant*)",
        "Bash(*.hooks/*)",
        "Bash(*.tokens/*)",
        "Bash(*user_prompt_submit*)",
        "Read(**/.tokens/**)"
      ],
      grant: nil
    },
    %{
      id: :type_into_tech_lead,
      use:
        "no session types into the TechLead's pane: the Owner's words come from the Owner. Write to the TechLead on " <>
          "the Card instead.",
      settings: ["Bash(*zellij action*)"],
      grant: nil
    },
    %{
      id: :edit_policy_files,
      use:
        "the settings file and the hook script hold the tool policy, and Conductor alone writes them: ask the Owner " <>
          "for a grant in the TechLead's chat to lift a rule.",
      settings: [
        "Edit(**/.claude/settings.local.json)",
        "Write(**/.claude/settings.local.json)",
        "Edit(**/.hooks/**)",
        "Write(**/.hooks/**)"
      ],
      grant: nil
    }
  ]

  @doc "The deny rule `id`."
  @spec rule(atom()) :: rule()
  def rule(id), do: Enum.find(@rules, &(&1.id == id))

  @doc "True when the deny rule `id` matches `call`."
  @spec refuses?(atom(), call()) :: boolean()
  def refuses?(:push_master, call),
    do: Enum.any?(commands(call), &(&1 =~ ~r/\Agit\b.*\bpush\b.*\bmaster\b/))

  def refuses?(:edit_agents_md, %{tool: tool, input: input}) when tool in @file_tools,
    do: Path.basename(path(input)) == "AGENTS.md"

  def refuses?(:edit_agents_md, call),
    do: writes?(call, ~r/(>>?|\btee\b(\s+-a)?)\s*\S*\bAGENTS\.md(\s|\z)/, ~r/\s\S*\bAGENTS\.md\z/)

  # shortcut: [sc-bf3ef1ab] the Gitea tool names labels by id, so the rule refuses each label removal on a Card that
  # has the label Irreversible, and a shell command only when it names the label; the upgrade path is the Card Fact
  # keeps each label's id, conductor#126
  # Enum.member?/2, not `in` a literal list: `cover` cannot compile that form here, and the coverage run of CI fails.
  def refuses?(:remove_irreversible, %{tool: "mcp__gitea__issue_write", input: input} = call),
    do: Enum.member?(@label_removals, input["method"]) and "Irreversible" in call.labels

  def refuses?(:remove_irreversible, call) do
    command = bash(call)
    command =~ ~r/\bIrreversible\b/ and command =~ ~r/\b(DELETE|remove|remove-labels?|labels)\b/i
  end

  def refuses?(:forge_owner_line, %{tool: "Read", input: input}),
    do: path(input) =~ ~r{(^|/)\.tokens/}

  def refuses?(:forge_owner_line, call),
    do: bash(call) =~ ~r{api/hooks/|api/commands/grant|\.hooks/|\.tokens/|user_prompt_submit}

  def refuses?(:type_into_tech_lead, call),
    do: bash(call) =~ ~r/\bzellij\b.*\baction\b/

  def refuses?(:edit_policy_files, %{tool: tool, input: input}) when tool in @file_tools do
    path = path(input)
    path =~ @settings_file or path =~ ~r{(^|/)\.hooks/}
  end

  def refuses?(:edit_policy_files, call),
    do:
      writes?(
        call,
        ~r{(>>?|\btee\b(\s+-a)?)\s*\S*\.claude/settings\.local\.json(\s|\z)},
        ~r{\s\S*\.claude/settings\.local\.json\z}
      )

  # The path of a file tool's call; "" when it names none.
  defp path(input), do: to_string(input["file_path"] || input["notebook_path"])

  # Each simple command of a Bash call's line, split at `&&`, `||`, `;`, `|` and new lines, without its leading
  # `VAR=value` words: so a rule matches the arguments of one command, not the words of the next one.
  defp commands(call) do
    call
    |> bash()
    |> String.split(~r/&&|\|\||[;|\n]/)
    |> Enum.map(&(&1 |> String.trim() |> String.replace(~r/\A(\w+=\S*\s+)+/, "")))
  end

  # True when the Bash call writes a file: `into` matches a redirection or a `tee` into it, and `last` matches it as
  # the last argument of a `sed -i`, `mv`, `cp` or `rm`. A command that only reads the file, or whose output names it,
  # writes nothing.
  defp writes?(call, into, last) do
    Enum.any?(commands(call), &(&1 =~ into or (&1 =~ ~r/\A(sed\s+-i|mv|cp|rm)\b/ and &1 =~ last)))
  end

  # The command line of a Bash call; "" for any other tool.
  defp bash(%{tool: "Bash", input: %{"command" => command}}) when is_binary(command), do: command
  defp bash(_call), do: ""

  @doc "The deny rule whose grant words `words` name, or nil."
  @spec granted_by(String.t()) :: rule() | nil
  def granted_by(words), do: Enum.find(@rules, &(&1.grant && words =~ &1.grant))
end
