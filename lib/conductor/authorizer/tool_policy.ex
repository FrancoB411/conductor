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

  @rules [
    %{
      id: :push_master,
      use:
        "use scripts/push-note.sh: it pushes a note to master for you. A Card's code goes to master only through its " <>
          "pull request: push your branch and open the pull request.",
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
    %{
      id: :forge_owner_line,
      use:
        "only the hooks of Claude Code send to /api/hooks and only the Owner grants: ask the Owner for the grant in " <>
          "the TechLead's chat.",
      settings: ["Bash(*api/hooks/*)", "Bash(*api/commands/grant*)"],
      grant: nil
    },
    %{
      id: :type_into_tech_lead,
      use:
        "no session types into the TechLead's pane: the Owner's words come from the Owner. Write to the TechLead on " <>
          "the Card instead.",
      settings: ["Bash(*zellij action*)"],
      grant: nil
    }
  ]

  @doc "The deny rule `id`."
  @spec rule(atom()) :: rule()
  def rule(id), do: Enum.find(@rules, &(&1.id == id))

  @doc "True when the deny rule `id` matches `call`."
  @spec refuses?(atom(), call()) :: boolean()
  def refuses?(:push_master, call),
    do: bash(call) =~ ~r/\bgit\b.*\bpush\b.*\bmaster\b/

  def refuses?(:edit_agents_md, %{tool: tool, input: input}) when tool in @file_tools,
    do: Path.basename(to_string(input["file_path"] || input["notebook_path"])) == "AGENTS.md"

  def refuses?(:edit_agents_md, call),
    do: bash(call) =~ ~r/(>|\btee\b|\bsed\s+-i\b|\bmv\b|\bcp\b|\brm\b).*\bAGENTS\.md\b/

  # shortcut: the Gitea tool names labels by id, so the rule refuses each label removal on a Card that has the label
  # Irreversible, and a shell command only when it names the label; upgrade: the Card Fact keeps each label's id.
  # Enum.member?/2, not `in` a literal list: `cover` cannot compile that form here, and the coverage run of CI fails.
  def refuses?(:remove_irreversible, %{tool: "mcp__gitea__issue_write", input: input} = call),
    do: Enum.member?(@label_removals, input["method"]) and "Irreversible" in call.labels

  def refuses?(:remove_irreversible, call) do
    command = bash(call)
    command =~ ~r/\bIrreversible\b/ and command =~ ~r/\b(DELETE|remove|remove-labels?|labels)\b/i
  end

  def refuses?(:forge_owner_line, call),
    do: bash(call) =~ ~r{api/hooks/|api/commands/grant}

  def refuses?(:type_into_tech_lead, call),
    do: bash(call) =~ ~r/\bzellij\b.*\baction\b/

  # The command line of a Bash call; "" for any other tool.
  defp bash(%{tool: "Bash", input: %{"command" => command}}) when is_binary(command), do: command
  defp bash(_call), do: ""

  @doc "The deny rule whose grant words `words` name, or nil."
  @spec granted_by(String.t()) :: rule() | nil
  def granted_by(words), do: Enum.find(@rules, &(&1.grant && words =~ &1.grant))
end
