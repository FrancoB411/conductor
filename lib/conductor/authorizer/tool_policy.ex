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

  A command is a tool call of the session: `%{tool: name, input: map, card: card | nil, labels: [label], label_ids:
  %{label => [id]}, file: file | nil}`. The card is the Card that the call names (`<repo>#<n>`), and the labels are
  that Card's labels, by name and by id, as the StateKeeper holds them. The file facts of a file tool's call of an
  Engineer (conductor#126) say whether its path is inside the Card's clone, whether git ignores it, and whether it is a
  locked file that the Card does not name; a call of any other kind has none.

  An Engineer's file rules follow git (guides/architecture/tool-policy.md, section 1): an edit outside its clone or of
  a file that git ignores is refused, a read of a secret file is refused, a locked file is refused unless the Card's
  Implementation Plan names it, and a production command is refused. No grant lifts them.
  """

  @typedoc "The file facts of one file tool's call of an Engineer."
  @type file :: %{inside: boolean(), ignored: boolean(), locked: boolean()}

  @typedoc "One tool call of a session."
  @type call :: %{
          required(:tool) => String.t(),
          required(:input) => map(),
          required(:card) => String.t() | nil,
          required(:labels) => [String.t()],
          required(:label_ids) => %{String.t() => [integer()]},
          optional(:file) => file() | nil
        }

  @typedoc "One deny rule."
  @type rule :: %{id: atom(), use: String.t(), settings: [String.t()], grant: Regex.t() | nil}

  @label_removals ["remove_label", "replace_labels", "clear_labels"]
  # The Irreversible label by its full scoped name, as `Conductor.Core.Facts.Card.irreversible/0` names it
  # (conductor#216). The Authorizer calls no module of Core, so it names the label here, and a test keeps the two equal.
  @irreversible "change/irreversible"
  @file_tools ["Edit", "Write", "MultiEdit", "NotebookEdit"]
  @read_tools ["Read" | @file_tools]
  # The secret files (conductor#126): `.envrc` and `.env` in any folder, and the token folder; and the key file
  # `secret-key-base`, which signs the tokens (conductor#311).
  @secret_path ~r{(^|/)(\.envrc|\.env|secret-key-base)\z|(^|/)\.tokens/}
  @key_file ~r/secret-key-base/
  @secret_word ~r{(^|[\s/"'=<])\.env(rc)?($|[\s"';|&)>])}
  @settings_file ~r{(^|/)\.claude/settings\.local\.json\z}

  # The long commands: each one can run longer than 30 seconds, or never ends. A simple command of a Bash call that
  # starts with one of them is long.
  @long_commands ~r/\A(make\s+(start|release)|mix\s+(test|precommit|release|compile|deps\.get|deps\.compile|dialyzer|phx\.server)|iex\s+-S\s+mix)\b/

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
      id: :remove_irreversible,
      use:
        "only the Owner removes the label change/irreversible: ask the Owner to write \"remove Irreversible from " <>
          "<repo>#<n>\" " <>
          "in the TechLead's chat. To change another label of the Card, add it with add_labels.",
      settings: [],
      grant: ~r/\bremove\b.*\bIrreversible\b/i
    },
    # shortcut: [sc-748420fc] the TechLead runs as the Linux user of Conductor and can read every token file of that
    # user, so the rule refuses each command that names the hook script, the token folder or the route of the chat; the
    # upgrade path is the TechLead's own Linux user, which cannot read the files of Conductor, conductor#271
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
    },
    %{
      id: :secret_file,
      use:
        "no session opens .envrc, .env, the token folder or the key that signs the tokens: they hold secrets. Read " <>
          "the setting's name in .env.example, and ask the Owner when the Card needs a new secret.",
      # The settings deny only a shell command that names .envrc or the key file. With a broken hook, the Card's own
      # Linux user is the backstop: it cannot read the files of Conductor's Linux user (conductor#107).
      # shortcut: [sc-9d41a6c2] the TechLead runs as the Linux user of Conductor, so only this rule keeps it from the
      # key file secret-key-base, which signs every token (conductor#311); the upgrade path is the TechLead's own Linux
      # user, which cannot read the files of Conductor, conductor#271
      settings: [
        "Read(**/.envrc)",
        "Edit(**/.envrc)",
        "Write(**/.envrc)",
        "Read(**/.env)",
        "Edit(**/.env)",
        "Write(**/.env)",
        "Bash(*.envrc*)",
        "Read(**/secret-key-base)",
        "Edit(**/secret-key-base)",
        "Write(**/secret-key-base)",
        "Bash(*secret-key-base*)"
      ],
      grant: nil
    },
    %{
      id: :file_outside_git,
      use:
        "an Engineer changes only files of its Card's clone that git does not ignore: tracked files and new files. " <>
          "Write the change in the clone, or ask the TechLead on the Card.",
      # Claude Code's patterns cannot name a file that git ignores, nor the clone, so only the hook refuses it; the
      # rule :secret_file names the secret files in the settings.
      settings: [],
      grant: nil
    },
    %{
      id: :locked_file,
      use:
        "this locked file changes only when the Card's Implementation Plan names it: ask the TechLead to name it " <>
          "there, and the Owner approves the Card again.",
      # The settings deny each locked file that the Card does not name, by its name, as the Adapter writes them.
      settings: [],
      grant: nil
    },
    %{
      id: :production_command,
      use:
        "no session runs terraform or tofu apply or destroy: the deploy of the repo changes production. Run plan, " <>
          "and the Card's pull request ships the change.",
      settings: [
        "Bash(*terraform apply*)",
        "Bash(*terraform destroy*)",
        "Bash(*tofu apply*)",
        "Bash(*tofu destroy*)"
      ],
      grant: nil
    },
    %{
      id: :long_command_in_foreground,
      use:
        "run this command in the background: call Bash again with the same command and run_in_background: true. " <>
          "Claude Code tells you when it ends, and you answer the Owner while it runs.",
      # Claude Code's patterns cannot see run_in_background, so only the hook refuses the command.
      settings: [],
      grant: ~r/\bforeground\b/i
    }
  ]

  @doc "The deny rule `id`."
  @spec rule(atom()) :: rule()
  def rule(id), do: Enum.find(@rules, &(&1.id == id))

  @doc "True when the deny rule `id` matches `call`."
  @spec refuses?(atom(), call()) :: boolean()
  def refuses?(:push_master, call),
    do: Enum.any?(commands(call), &(&1 =~ ~r/\Agit\b.*\bpush\b.*\bmaster\b/))

  # The Gitea tool names a label by its id, so the rule reads the ids of the Irreversible label from the Card's labels
  # (conductor#126): it refuses a call that takes off one of those ids, and lets every other label change pass. A Card
  # whose ids it does not know yet, such as one saved before conductor#126, gets the old answer: each removal is
  # refused.
  # Enum.member?/2, not `in` a literal list: `cover` cannot compile that form here, and the coverage run of CI fails.
  # The rule reads the label by its full scoped name only (conductor#216).
  def refuses?(:remove_irreversible, %{tool: "mcp__gitea__issue_write", input: input} = call) do
    Enum.member?(@label_removals, input["method"]) and Enum.member?(call.labels, @irreversible) and
      takes_off?(input, Map.get(call.label_ids, @irreversible, []))
  end

  def refuses?(:remove_irreversible, call) do
    command = bash(call)

    String.contains?(command, @irreversible) and
      command =~ ~r/\b(DELETE|remove|remove-labels?|labels)\b/i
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

  # The Bash tool's `run_in_background` field is true for a call in the background; any other value is the foreground.
  def refuses?(:long_command_in_foreground, %{tool: "Bash", input: input} = call),
    do: input["run_in_background"] != true and Enum.any?(commands(call), &(&1 =~ @long_commands))

  def refuses?(:long_command_in_foreground, _call), do: false

  # A read or a change of a secret file: `.envrc`, `.env` or the token folder, by any file tool, or a shell command
  # that names `.envrc` or `.env` as a file (conductor#126). `.env.example` is no secret: git tracks it.
  def refuses?(:secret_file, %{tool: tool, input: input}) when tool in @read_tools,
    do: path(input) =~ @secret_path

  def refuses?(:secret_file, call), do: bash(call) =~ @secret_word or bash(call) =~ @key_file

  # An edit of a file outside the Card's clone, or of a file that git ignores there: the file facts of the call
  # (conductor#126). A call with no file facts, such as one of the TechLead, names no clone.
  def refuses?(:file_outside_git, %{tool: tool, file: %{inside: inside, ignored: ignored}})
      when tool in @file_tools,
      do: not inside or ignored

  def refuses?(:file_outside_git, _call), do: false

  # An edit of a locked file that the Card's Implementation Plan does not name (conductor#126).
  def refuses?(:locked_file, %{tool: tool, file: %{locked: locked}}) when tool in @file_tools,
    do: locked

  def refuses?(:locked_file, _call), do: false

  def refuses?(:production_command, call),
    do: Enum.any?(commands(call), &(&1 =~ ~r/\A(terraform|tofu)\b.*\b(apply|destroy)\b/))

  # True when the label call of `input` takes off one of `ids`, the ids of the Irreversible label; with no known id,
  # each removal takes it off.
  defp takes_off?(_input, []), do: true
  defp takes_off?(%{"method" => "remove_label", "label_id" => id}, ids), do: Enum.member?(ids, id)

  defp takes_off?(%{"method" => "replace_labels"} = input, ids),
    do: not Enum.any?(List.wrap(input["labels"]), &Enum.member?(ids, &1))

  defp takes_off?(_input, _ids), do: true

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
