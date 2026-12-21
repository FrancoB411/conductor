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

  Seven rules read the command line of a Bash call: the text rules. Each one reads the line in the written grammar of
  `Conductor.Authorizer.ShellLine`, so it refuses its command in each shape of that grammar, and it refuses a command
  that hides a forbidden word in eval, sh -c, `$(...)`, backticks or base64 -d (conductor#409). The rules guide a
  cooperative session; Gitea's protected master and the Card's Linux user enforce (guides/architecture/tool-policy.md,
  section 1).
  """

  alias Conductor.Authorizer.ShellLine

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

  # The rules that read the command line of a Bash call (conductor#409).
  @text_rules [
    :push_master,
    :remove_irreversible,
    :forge_owner_line,
    :type_into_tech_lead,
    :edit_policy_files,
    :secret_file,
    :production_command
  ]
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
        "use a pull request: push your branch and open the pull request. A change goes to master only through it.",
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
      settings: ["Bash(*tmux send*tech-lead*)", "Bash(*tmux paste*tech-lead*)"],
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
    },
    # conductor#507: the Owner's click on an option of the question tool grants, so only the Owner fills the answers.
    # Claude Code keeps answers that the call's input holds already, and shows them as the Owner's.
    %{
      id: :answer_own_question,
      use:
        "ask the question tool with questions only, and leave out answers: the Owner clicks the answer, and a click " <>
          "on a grant line, such as \"start <repo>#<n>\", grants as the Owner's typed line does.",
      # Claude Code's patterns cannot see the fields of a tool's input, so only the hook refuses the call.
      settings: [],
      grant: nil
    },
    # conductor#650: an Engineer asks the TechLead on its Card, never in a dialog. A dialog blocks the Engineer, and no
    # comment of the TechLead reaches a session that waits on a dialog. The question comment makes the Card wait on the
    # TechLead, whose to-do list quotes it.
    %{
      id: :ask_with_comment,
      use:
        "ask with a comment on your Card, not with the question tool: write the question as a Card comment that " <>
          "starts with \"Question:\", then end your turn. The TechLead answers on the Card, and Conductor types the " <>
          "answer into your session.",
      settings: ["AskUserQuestion"],
      grant: nil
    }
  ]

  @doc "The deny rule `id`."
  @spec rule(atom()) :: rule()
  def rule(id), do: Enum.find(@rules, &(&1.id == id))

  @doc "True when the deny rule `id` matches `call`."
  @spec refuses?(atom(), call()) :: boolean()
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

  def refuses?(:forge_owner_line, %{tool: "Read", input: input}),
    do: path(input) =~ ~r{(^|/)\.tokens/}

  def refuses?(:edit_policy_files, %{tool: tool, input: input}) when tool in @file_tools do
    path = path(input)
    path =~ @settings_file or path =~ ~r{(^|/)\.hooks/}
  end

  # The Bash tool's `run_in_background` field is true for a call in the background; any other value is the foreground.
  def refuses?(:long_command_in_foreground, %{tool: "Bash", input: input} = call),
    do:
      input["run_in_background"] != true and
        Enum.any?(
          ShellLine.read(bash(call)).commands,
          &(Enum.join(&1.words, " ") =~ @long_commands)
        )

  def refuses?(:long_command_in_foreground, _call), do: false

  # A call of the question tool whose input holds answers or a typed response: the model wrote them, not the Owner
  # (conductor#507).
  def refuses?(:answer_own_question, %{tool: "AskUserQuestion", input: input}),
    do: Map.has_key?(input, "answers") or Map.has_key?(input, "response")

  def refuses?(:answer_own_question, _call), do: false

  # Each call of the question tool: an Engineer asks with a Card comment (conductor#650).
  def refuses?(:ask_with_comment, %{tool: tool}), do: tool == "AskUserQuestion"

  # A read or a change of a secret file: `.envrc`, `.env` or the token folder, by any file tool, or a shell command
  # that names `.envrc` or `.env` as a file (conductor#126). `.env.example` is no secret: git tracks it.
  def refuses?(:secret_file, %{tool: tool, input: input}) when tool in @read_tools,
    do: path(input) =~ @secret_path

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

  # A text rule reads the command line of a Bash call (conductor#409): it refuses a forbidden command in each shape of
  # the grammar of `ShellLine`, and a command that hides a forbidden word from that grammar.
  def refuses?(id, call) when id in @text_rules do
    line = bash(call)
    read = ShellLine.read(line)
    plain?(id, line, read) or hidden_text(id, read) != nil
  end

  @doc """
  The `use` line of the deny rule `id` for `call`. A call that hides the forbidden command in eval, sh -c, `$(...)`,
  backticks or base64 -d gets a line that names its plain form first (conductor#409).
  """
  @spec use(atom(), call()) :: String.t()
  def use(id, call) do
    text = if Enum.member?(@text_rules, id), do: hidden_text(id, ShellLine.read(bash(call)))

    case text do
      nil ->
        rule(id).use

      text ->
        "this call hides `#{String.replace(String.trim(text), ~r/\s+/, " ")}` in eval, sh -c, $(...), backticks or " <>
          "base64 -d, which the tool policy does not read: write the command in its plain form. " <>
          rule(id).use
    end
  end

  # True when a simple command of the line is the forbidden command of rule `id`. A rule of words reads the whole
  # line, so it matches in each shape.
  defp plain?(:push_master, _line, read) do
    Enum.any?(read.commands, fn
      %{words: ["git" | words]} ->
        case ShellLine.git_command(words) do
          ["push" | args] -> Enum.any?(args, &(&1 =~ ~r{\A\+?([^:]*:)?(refs/heads/)?master\z}))
          _other -> false
        end

      _command ->
        false
    end)
  end

  defp plain?(:production_command, _line, read) do
    Enum.any?(read.commands, fn
      %{words: [program | args]} when program in ["terraform", "tofu"] ->
        Enum.any?(args, &Enum.member?(["apply", "destroy"], &1))

      _command ->
        false
    end)
  end

  defp plain?(:edit_policy_files, _line, read), do: Enum.any?(read.commands, &writes_settings?/1)

  # A rule of words reads each simple command as the grammar reads it, with no escape, quote or joined line, and the
  # whole line too, so a word in a `VAR=value` prefix counts.
  defp plain?(id, line, read),
    do: names?(id, line) or Enum.any?(read.commands, &names?(id, text(&1)))

  # The words and the redirections of a simple command, as one text.
  defp text(%{words: words, redirects: redirects}),
    do: Enum.join(words ++ Enum.map(redirects, fn {op, target} -> "#{op} #{target}" end), " ")

  # True when a text holds the words of rule `id`.
  defp names?(:remove_irreversible, text),
    do:
      String.contains?(text, @irreversible) and
        text =~ ~r/\b(DELETE|remove|remove-labels?|labels)\b/i

  defp names?(:forge_owner_line, text),
    do: text =~ ~r{api/hooks/|api/commands/grant|\.hooks/|\.tokens/|user_prompt_submit}

  # The TechLead runs in the tmux session `tech-lead` (`ClaudeCode.Place.session/1`): `send-keys` and `paste-buffer`, or
  # their short forms `send` and `pasteb`, type into its pane.
  defp names?(:type_into_tech_lead, text),
    do: text =~ ~r/\btmux\b.*\b(send(-keys)?|paste(-buffer|b))\b.*\btech-lead\b/s

  defp names?(:secret_file, text), do: text =~ @secret_word or text =~ @key_file

  # The first text that the line hides from the grammar with a forbidden word of rule `id` near, or nil.
  defp hidden_text(id, read), do: Enum.find(read.hidden, &near?(id, &1))

  defp near?(:push_master, text), do: text =~ ~r/\bpush\b.*\bmaster\b/s

  defp near?(:production_command, text),
    do: text =~ ~r/\b(terraform|tofu)\b.*\b(apply|destroy)\b/s

  defp near?(:edit_policy_files, text),
    do: text =~ ~r{\.claude/settings\.local\.json} and text =~ ~r/>|\b(tee|sed|mv|cp|rm)\b/

  defp near?(id, text), do: names?(id, text)

  # True when a simple command writes the settings file: a redirection or a `tee` into it, a `sed -i`, `mv` or `cp`
  # whose last argument it is, or an `rm` of it. A command that only reads the file writes nothing.
  defp writes_settings?(%{words: words, redirects: redirects}) do
    Enum.any?(redirects, fn {op, target} ->
      Enum.member?([">", ">>", ">|", "&>", "&>>", "<>"], op) and target =~ @settings_file
    end) or writes_file?(words)
  end

  defp writes_file?(["tee" | args]), do: Enum.any?(args, &(&1 =~ @settings_file))
  defp writes_file?(["rm" | args]), do: Enum.any?(args, &(&1 =~ @settings_file))

  defp writes_file?(["sed" | args]),
    do:
      Enum.any?(args, &(&1 =~ ~r/\A(-[a-zA-Z]*i|--in-place)/)) and
        List.last(args) =~ @settings_file

  defp writes_file?([program | [_ | _] = args]) when program in ["mv", "cp"],
    do: List.last(args) =~ @settings_file

  defp writes_file?(_words), do: false

  # True when the label call of `input` takes off one of `ids`, the ids of the Irreversible label; with no known id,
  # each removal takes it off.
  defp takes_off?(_input, []), do: true
  defp takes_off?(%{"method" => "remove_label", "label_id" => id}, ids), do: Enum.member?(ids, id)

  defp takes_off?(%{"method" => "replace_labels"} = input, ids),
    do: not Enum.any?(List.wrap(input["labels"]), &Enum.member?(ids, &1))

  defp takes_off?(_input, _ids), do: true

  # The path of a file tool's call; "" when it names none.
  defp path(input), do: to_string(input["file_path"] || input["notebook_path"])

  # The command line of a Bash call; "" for any other tool.
  defp bash(%{tool: "Bash", input: %{"command" => command}}) when is_binary(command), do: command
  defp bash(_call), do: ""

  @doc "The deny rule whose grant words `words` name, or nil."
  @spec granted_by(String.t()) :: rule() | nil
  def granted_by(words), do: Enum.find(@rules, &(&1.grant && words =~ &1.grant))
end
