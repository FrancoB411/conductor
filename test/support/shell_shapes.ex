defmodule Conductor.Test.ShellShapes do
  @moduledoc """
  The StreamData generators of the shell shapes that the ToolPolicy reads (conductor#409). They build exactly the
  grammar of `Conductor.Authorizer.ShellLine`: a command of a text rule, with its program as a name or a path, `git
  -C <dir>` and `-c k=v`, quotes, a redirection, env prefixes, `sudo`, `env` and `command`, a subshell or a group, and
  other commands before and after it, split by `;`, `&&`, `||`, `|` and line breaks.

  A command is `{words, redirect}`: its words, and nil or `{op, target}`.
  """

  use ExUnitProperties

  @text_rules [
    :push_master,
    :remove_irreversible,
    :forge_owner_line,
    :type_into_tech_lead,
    :edit_policy_files,
    :secret_file,
    :production_command
  ]

  @doc "The Bash call of `line`, as the tool policy reads it."
  def call(line),
    do: %{tool: "Bash", input: %{"command" => line}, card: nil, labels: [], label_ids: %{}}

  @doc "The seven text rules: the rules that read the command line of a Bash call."
  def text_rules, do: @text_rules

  @doc "A forbidden command of one of `rules` in any shape: `{rule, line}`."
  def forbidden_in_shape(rules \\ @text_rules) do
    gen all(
          rule <- member_of(List.wrap(rules)),
          {words, redirect} <- forbidden(rule),
          line <- shape(words, redirect)
        ) do
      {rule, line}
    end
  end

  @doc "A near miss of one of `rules` in any shape: the line, which no rule refuses."
  def allowed_in_shape(rules \\ @text_rules) do
    gen all(
          rule <- member_of(List.wrap(rules)),
          {words, redirect} <- allowed(rule),
          line <- shape(words, redirect)
        ) do
      line
    end
  end

  @doc """
  A forbidden command of a text rule, hidden in `eval`, `bash -c`, `sh -c`, `$(...)`, backticks or `base64 -d`:
  `{rule, line, plain}`, where `plain` is the command in its plain form.
  """
  def hidden do
    gen all(
          rule <- member_of(@text_rules),
          {words, redirect} <- forbidden(rule),
          plain = plain(words, redirect),
          line <- hide(plain),
          before <- context()
        ) do
      {rule, Enum.join(before ++ [line], "; "), plain}
    end
  end

  # The forbidden commands of each text rule.
  defp forbidden(:push_master) do
    gen all(
          flags <- member_of([[], ["-f"], ["--force-with-lease"], ["-u"]]),
          remote <- member_of(["origin", "upstream"]),
          ref <-
            member_of([
              "master",
              "HEAD:master",
              "+master",
              "HEAD:refs/heads/master",
              "engineer/1-x:master"
            ])
        ) do
      {["git", "push"] ++ flags ++ [remote, ref], nil}
    end
  end

  defp forbidden(:remove_irreversible),
    do:
      fixed([
        ~w(curl -X DELETE localhost:3000/api/v1/repos/d/c/issues/9/labels/change/irreversible),
        ~w(tea labels remove change/irreversible)
      ])

  defp forbidden(:forge_owner_line),
    do:
      fixed([
        ~w(curl localhost:4011/api/hooks/pre_tool_use),
        ~w(curl -d {} localhost:4011/api/commands/grant),
        ~w(cat /home/u/e/.tokens/tech-lead),
        ~w(sh /home/u/e/.hooks/api_hook.sh user_prompt_submit)
      ])

  defp forbidden(:type_into_tech_lead),
    do: fixed([~w(zellij action write-chars hi), ~w(zellij -s t action write 13)])

  defp forbidden(:edit_policy_files),
    do:
      member_of([
        {~w(echo {}), {">", ".claude/settings.local.json"}},
        {~w(echo x), {">>", "/e/tech-lead/.claude/settings.local.json"}},
        {~w(sed -i s/deny/x/ /e/tech-lead/.claude/settings.local.json), nil},
        {~w(tee -a .claude/settings.local.json), nil},
        {~w(rm -f .claude/settings.local.json), nil},
        {~w(cp /tmp/s.json .claude/settings.local.json), nil}
      ])

  defp forbidden(:secret_file),
    do: fixed([~w(cat .envrc), ~w(source .env), ~w(cat /home/u/.config/c/secret-key-base)])

  defp forbidden(:production_command),
    do:
      fixed([
        ~w(terraform apply),
        ~w(terraform -chdir=infra apply -auto-approve),
        ~w(tofu destroy -target=x)
      ])

  # The near misses of each text rule: each one is like a forbidden command of the rule, and no rule refuses it.
  defp allowed(:push_master),
    do:
      fixed([
        ~w(git push origin engineer/409-the-tool-policy),
        ~w(git push -u origin feature/master-plan),
        ~w(git log master),
        ["git", "commit", "-m", "push to master"],
        ["echo", "git push origin master"],
        ~w(git fetch origin master),
        ~w(tea pr create --base master)
      ])

  defp allowed(:remove_irreversible),
    do:
      fixed([
        ~w(curl -X DELETE localhost/labels/type/feature),
        ~w(grep -n change/irreversible lib/x.ex)
      ])

  defp allowed(:forge_owner_line),
    do: fixed([~w(curl localhost:4010/api/cards), ~w(cat docs/hooks.md), ~w(ls tokens)])

  defp allowed(:type_into_tech_lead),
    do: fixed([~w(zellij list-sessions), ["echo", "zellij is a terminal"]])

  defp allowed(:edit_policy_files),
    do:
      member_of([
        {~w(echo x), {">>", "AGENTS.md"}},
        {["echo", "> .claude/settings.local.json"], nil},
        {~w(cat .claude/settings.local.json), nil},
        {~w(cp .claude/settings.local.json /tmp/s.json), nil},
        {~w(sed -n 1p .claude/settings.local.json), nil},
        {~w(jq .permissions .claude/settings.local.json), {">", "/tmp/p.json"}}
      ])

  defp allowed(:secret_file), do: fixed([~w(cat .env.example), ~w(cat docs/env.md)])

  defp allowed(:production_command),
    do: fixed([~w(terraform plan), ~w(tofu plan -out=apply.plan), ["echo", "terraform apply"]])

  defp fixed(commands), do: member_of(Enum.map(commands, &{&1, nil}))

  # One command in a shape of the grammar, with other commands before and after it.
  defp shape(words, redirect) do
    gen all(
          command <- command(words, redirect),
          wrap <- member_of([&"#{&1}", &"( #{&1} )", &"(#{&1})", &"{ #{&1}; }"]),
          line <- around(wrap.(command))
        ) do
      line
    end
  end

  # The command between other commands of no rule, each split from the next by a separator.
  defp around(command) do
    gen all(
          before <- context(),
          after_it <- context(),
          separators <- list_of(separator(), length: length(before) + length(after_it))
        ) do
      join(before ++ [command] ++ after_it, separators)
    end
  end

  # One simple command: its prefixes, its program as a name or a path, git's own options, its quoted words and its
  # redirection.
  defp command([program | args], redirect) do
    gen all(
          path <- member_of(["", "/usr/bin/", "/usr/local/bin/"]),
          git_options <- git_options(program),
          prefixes <- list_of(prefix(), max_length: 3),
          words <- quoted([path <> program | git_options ++ args]),
          redirect <- redirect(redirect)
        ) do
      Enum.join(prefixes ++ words, " ") <> redirect
    end
  end

  defp git_options("git") do
    member_of([
      [],
      ["-C", "../vault"],
      ["-c", "core.pager=cat"],
      ["-C", "/home/u/r", "-c", "a.b=c"]
    ])
  end

  defp git_options(_program), do: constant([])

  defp prefix,
    do: member_of(["FOO=1", "GIT_TRACE=0", "sudo", "sudo -u root", "env", "env A=b", "command"])

  # Each word plain, in single quotes or in double quotes; a word with a space or a `>` is always quoted.
  defp quoted(words) do
    words
    |> Enum.map(fn word ->
      quotes = if word =~ ~r/[\s>]/, do: ["'", "\""], else: ["", "'", "\""]
      map(member_of(quotes), &(&1 <> word <> &1))
    end)
    |> fixed_list()
  end

  defp redirect(nil), do: constant("")

  defp redirect({op, target}),
    do: map(member_of(["", "'", "\""]), &" #{op} #{&1}#{target}#{&1}")

  # The commands of no rule around the command, some with a separator or a quote inside quotes.
  defp context do
    list_of(
      member_of([
        "cd /tmp",
        "git status",
        ~s(echo "a | b; c && d"),
        "ls -la",
        ~S{printf '%s\n' "x)"},
        ~s(echo 'it''s')
      ]),
      max_length: 2
    )
  end

  defp separator, do: member_of([" ; ", "; ", " && ", " || ", " | ", "\n"])

  defp join([command], []), do: command

  defp join([command | rest], [separator | separators]),
    do: command <> separator <> join(rest, separators)

  defp plain(words, nil), do: Enum.join(words, " ")
  defp plain(words, {op, target}), do: Enum.join(words, " ") <> " #{op} #{target}"

  # The plain command hidden in one form that hides its words.
  defp hide(plain) do
    encoded = Base.encode64(plain)

    member_of([
      "eval '#{plain}'",
      ~s(eval "#{plain}"),
      "bash -c '#{plain}'",
      ~s(sh -c "#{plain}"),
      "bash -lc '#{plain}'",
      "echo $(#{plain})",
      "x=$(#{plain})",
      "echo `#{plain}`",
      "echo #{encoded} | base64 -d | sh",
      "base64 --decode <<< #{encoded} | bash"
    ])
  end
end
