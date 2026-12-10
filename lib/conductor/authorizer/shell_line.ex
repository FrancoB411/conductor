defmodule Conductor.Authorizer.ShellLine do
  @moduledoc """
  Reads the command line of a Bash call into its simple commands, for the text rules of
  `Conductor.Authorizer.ToolPolicy` (conductor#409). A shell cannot be fully read without running it, so this module
  reads a written grammar of shapes. A rule refuses a forbidden command in each shape of it. A command that hides its
  words from it is refused when a forbidden word is near
  (docs/decisions/20261209230237-the-tool-policy-reads-a-written-grammar.md).

  The generators of `Conductor.Test.ShellShapes` build each shape of this grammar, so a change to the grammar changes
  them too.

  ## The grammar

  - **Separators.** `;`, `&&`, `||`, `|`, `|&`, `&`, a line break, `(` and `)` split the line into simple commands.
    A separator inside quotes is a letter of a word.
  - **Quotes.** `'...'` holds its letters as they are. `"..."` holds its letters, and a `\\` keeps the next letter. A
    `\\` outside quotes keeps the next letter, and a `\\` before a line break joins two lines. A `#` at the start of a
    word starts a comment, to the end of the line.
  - **Redirections.** `>`, `>>`, `>|`, `&>`, `&>>`, `<`, `<<`, `<<<`, `<>`, `>&` and `<&`, with an optional number
    before them, take the next word as their target.
  - **Prefixes.** A command may start with `VAR=value` words, `sudo` and its options, `env` with its options and
    `VAR=value` words, `command`, and `{`, in any order. The command is the words after them.
  - **A path to a program.** `/usr/bin/git` is the program `git`: the program is the last part of its path.
  - **Subshells and groups.** `( ... )` and `{ ...; }` hold commands of the same grammar.
  - **Git's own options.** `git -C <dir>`, `git -c k=v` and options such as `--no-pager` before the git command:
    `git_command/1` skips them.

  A rule may miss each other shape, such as `xargs`, `find -exec` or a script file.

  ## The forms that hide words

  The grammar cannot read the words inside these forms, so `read/1` gives each one as a hidden text:

  - the arguments of `eval`;
  - the word after the `-c` of `sh`, `bash`, `zsh`, `dash` or `ksh`;
  - the text inside `$(...)` and inside backticks;
  - each word of the line that `base64` decodes, when a command of the line is `base64 -d` or `base64 --decode`;
  - a command whose program is a variable, such as `$cmd push`. When the line sets that variable with a `VAR=value`
    word, the command with the value in place of the variable comes first, so `g=git; $g push` shows `git push`.

  When the line has a hidden text, the values of its `VAR=value` words are hidden texts too, so `X='...'; eval "$X"`
  shows its words.
  """

  @typedoc "One simple command: its words with no prefix, and its redirections as `{op, target}`."
  @type command :: %{words: [String.t()], redirects: [{String.t(), String.t()}]}

  @typedoc "A line, read: its simple commands, and the texts that it hides from the grammar."
  @type t :: %{commands: [command()], hidden: [String.t()]}

  @shells ~w(sh bash zsh dash ksh)
  @sudo_arg_options ~w(-u -g -C -D -h -p -r -t -U -T)
  @env_arg_options ~w(-u -C -S --unset --chdir --split-string)
  @redirects ~w(&>> &> >> >| >& > <<< << <& <> <)
  @separators ["&&", "||", "|&", ";", "|", "&", "\n", "(", ")"]

  @doc "The simple commands of `line`, and the texts that it hides."
  @spec read(String.t()) :: t()
  def read(line) do
    {tokens, substituted} = lex(line, nil, [], [])
    commands = tokens |> Enum.reverse() |> split() |> Enum.map(&command/1)
    assigned = commands |> Enum.flat_map(& &1.values) |> Map.new()
    hidden = substituted ++ Enum.flat_map(commands, &hidden(&1, assigned)) ++ decoded(commands)
    values = if hidden == [], do: [], else: Map.values(assigned)

    %{commands: Enum.map(commands, &Map.delete(&1, :values)), hidden: hidden ++ values}
  end

  @doc "The words of a `git` command after git's own options `-C <dir>` and `-c k=v`: `[\"push\", ...]`."
  @spec git_command([String.t()]) :: [String.t()]
  def git_command([option, _value | rest]) when option in ["-C", "-c"], do: git_command(rest)
  def git_command(["-" <> _option | rest]), do: git_command(rest)
  def git_command(words), do: words

  # The lexer: the tokens of the line, newest first, each `{:word, text}`, `:separator` or `{:redirect, op}`, and the
  # texts of each `$(...)` and backticks, in order.
  defp lex(<<>>, word, tokens, hidden), do: {push(tokens, word), Enum.reverse(hidden)}

  defp lex("\\\n" <> rest, word, tokens, hidden), do: lex(rest, word, tokens, hidden)

  defp lex(<<"\\", char, rest::binary>>, word, tokens, hidden),
    do: lex(rest, add(word, <<char>>), tokens, hidden)

  defp lex("'" <> rest, word, tokens, hidden) do
    {text, rest} = until(rest, "'")
    lex(rest, add(word, text), tokens, hidden)
  end

  defp lex("\"" <> rest, word, tokens, hidden) do
    {text, inner, rest} = double_quoted(rest, "", [])
    lex(rest, add(word, text), tokens, inner ++ hidden)
  end

  defp lex("$(" <> rest, word, tokens, hidden) do
    {text, rest} = balanced(rest, 1, "")
    lex(rest, add(word, "$(" <> text <> ")"), tokens, [text | hidden])
  end

  defp lex("`" <> rest, word, tokens, hidden) do
    {text, rest} = until(rest, "`")
    lex(rest, add(word, "`" <> text <> "`"), tokens, [text | hidden])
  end

  defp lex("#" <> rest, nil, tokens, hidden) do
    {_comment, rest} = until(rest, "\n")
    lex("\n" <> rest, nil, tokens, hidden)
  end

  defp lex(<<char, rest::binary>>, word, tokens, hidden) when char in [?\s, ?\t],
    do: lex(rest, nil, push(tokens, word), hidden)

  defp lex(line, word, tokens, hidden) do
    case operator(line) do
      {:redirect, op, rest} ->
        # A number before the operator names a file descriptor, as in `2>`; it is no word.
        tokens = if word && word =~ ~r/\A\d+\z/, do: tokens, else: push(tokens, word)
        lex(rest, nil, [{:redirect, op} | tokens], hidden)

      {:separator, rest} ->
        lex(rest, nil, [:separator | push(tokens, word)], hidden)

      nil ->
        <<char, rest::binary>> = line
        lex(rest, add(word, <<char>>), tokens, hidden)
    end
  end

  defp operator(line) do
    redirect = Enum.find(@redirects, &String.starts_with?(line, &1))
    separator = Enum.find(@separators, &String.starts_with?(line, &1))

    cond do
      redirect ->
        {:redirect, redirect,
         binary_part(line, byte_size(redirect), byte_size(line) - byte_size(redirect))}

      separator ->
        {:separator,
         binary_part(line, byte_size(separator), byte_size(line) - byte_size(separator))}

      true ->
        nil
    end
  end

  defp add(nil, text), do: text
  defp add(word, text), do: word <> text

  defp push(tokens, nil), do: tokens
  defp push(tokens, word), do: [{:word, word} | tokens]

  # The text up to `stop`, and the rest after it; the whole rest when no `stop` comes.
  defp until(text, stop) do
    case String.split(text, stop, parts: 2) do
      [inside, rest] -> {inside, rest}
      [inside] -> {inside, ""}
    end
  end

  # The text of a double-quoted part up to its closing quote, the texts of each `$(...)` and backticks inside it, and
  # the rest.
  defp double_quoted(<<>>, text, hidden), do: {text, hidden, ""}
  defp double_quoted("\"" <> rest, text, hidden), do: {text, hidden, rest}

  defp double_quoted(<<"\\", char, rest::binary>>, text, hidden) when char in [?", ?\\, ?$, ?`],
    do: double_quoted(rest, text <> <<char>>, hidden)

  defp double_quoted("$(" <> rest, text, hidden) do
    {inner, rest} = balanced(rest, 1, "")
    double_quoted(rest, text <> "$(" <> inner <> ")", [inner | hidden])
  end

  defp double_quoted("`" <> rest, text, hidden) do
    {inner, rest} = until(rest, "`")
    double_quoted(rest, text <> "`" <> inner <> "`", [inner | hidden])
  end

  defp double_quoted(<<char, rest::binary>>, text, hidden),
    do: double_quoted(rest, text <> <<char>>, hidden)

  # The text of a `$(...)` up to its closing parenthesis, with quotes and nested parentheses skipped, and the rest.
  defp balanced(<<>>, _depth, text), do: {text, ""}
  defp balanced(")" <> rest, 1, text), do: {text, rest}
  defp balanced(")" <> rest, depth, text), do: balanced(rest, depth - 1, text <> ")")
  defp balanced("(" <> rest, depth, text), do: balanced(rest, depth + 1, text <> "(")

  defp balanced(<<quote, rest::binary>>, depth, text) when quote in [?', ?"] do
    {inside, rest} = until(rest, <<quote>>)
    balanced(rest, depth, text <> <<quote>> <> inside <> <<quote>>)
  end

  defp balanced(<<"\\", char, rest::binary>>, depth, text),
    do: balanced(rest, depth, text <> "\\" <> <<char>>)

  defp balanced(<<char, rest::binary>>, depth, text),
    do: balanced(rest, depth, text <> <<char>>)

  # The tokens of each simple command; a command with no token is dropped.
  defp split(tokens) do
    tokens
    |> Enum.chunk_by(&(&1 == :separator))
    |> Enum.reject(&(hd(&1) == :separator))
  end

  # One simple command from its tokens: its words without the prefixes, its redirections, and its `VAR=value` words as
  # `{name, value}`.
  defp command(tokens) do
    {words, redirects} = words_and_redirects(tokens, [], [])
    {words, values} = strip(words, [])
    %{words: program(words), redirects: redirects, values: values}
  end

  defp words_and_redirects([], words, redirects),
    do: {Enum.reverse(words), Enum.reverse(redirects)}

  defp words_and_redirects([{:redirect, op}, {:word, target} | rest], words, redirects),
    do: words_and_redirects(rest, words, [{op, target} | redirects])

  defp words_and_redirects([{:redirect, op} | rest], words, redirects),
    do: words_and_redirects(rest, words, [{op, ""} | redirects])

  defp words_and_redirects([{:word, word} | rest], words, redirects),
    do: words_and_redirects(rest, [word | words], redirects)

  # The words after the prefixes `VAR=value`, `sudo`, `env`, `command` and `{`, and the `VAR=value` words as
  # `{name, value}`.
  defp strip([], values), do: {[], Enum.reverse(values)}
  defp strip(["{" | rest], values), do: strip(rest, values)

  defp strip([word | rest] = words, values) do
    case prefix(word) do
      {:value, name, value} -> strip(rest, [{name, value} | values])
      {:options, with_value} -> strip(options(rest, with_value), values)
      nil -> {words, Enum.reverse(values)}
    end
  end

  # What a prefix word is: a `VAR=value` word with its name and value, or a program of prefixes whose options take a
  # value; nil for the program of the command.
  defp prefix(word) do
    if word =~ ~r/\A[A-Za-z_][A-Za-z0-9_]*=/ do
      [name, value] = String.split(word, "=", parts: 2)
      {:value, name, value}
    else
      prefix_program(Path.basename(word))
    end
  end

  defp prefix_program("sudo"), do: {:options, @sudo_arg_options}
  defp prefix_program("env"), do: {:options, @env_arg_options}
  defp prefix_program("command"), do: {:options, []}
  defp prefix_program(_program), do: nil

  # The words after the options of a prefix; an option in `with_value` takes the next word too.
  defp options(["--" | rest], _with_value), do: rest

  defp options(["-" <> _ = option | rest], with_value) when option != "-" do
    if option in with_value,
      do: options(Enum.drop(rest, 1), with_value),
      else: options(rest, with_value)
  end

  defp options(words, _with_value), do: words

  defp program([program | args]) do
    if String.starts_with?(program, "$"),
      do: [program | args],
      else: [Path.basename(program) | args]
  end

  defp program([]), do: []

  # The texts that one command hides: the arguments of eval, the word after a shell's -c, and a command whose program
  # is a variable, with the value that the line sets in place of the variable first.
  defp hidden(%{words: ["eval" | args]}, _assigned), do: [Enum.join(args, " ")]

  defp hidden(%{words: [shell | args]}, _assigned) when shell in @shells do
    case Enum.drop_while(args, &(not (&1 =~ ~r/\A-[a-zA-Z]*c[a-zA-Z]*\z/))) do
      [_flag, text | _rest] -> [text]
      _no_text -> []
    end
  end

  defp hidden(%{words: ["$" <> variable | args] = words}, assigned) do
    case Map.fetch(assigned, String.trim(variable, "{") |> String.trim("}")) do
      {:ok, value} -> [Enum.join([value | args], " "), Enum.join(words, " ")]
      :error -> [Enum.join(words, " ")]
    end
  end

  defp hidden(_command, _assigned), do: []

  # Each word of the line that base64 decodes into text, when a command of the line decodes base64.
  defp decoded(commands) do
    if Enum.any?(commands, &base64_decode?/1) do
      for command <- commands,
          word <- command.words ++ Enum.map(command.redirects, &elem(&1, 1)),
          text = decode(word),
          text != nil,
          do: text
    else
      []
    end
  end

  defp base64_decode?(%{words: ["base64" | args]}),
    do: Enum.any?(args, &(&1 in ["--decode", "-D"] or &1 =~ ~r/\A-[a-zA-Z]*d/))

  defp base64_decode?(_command), do: false

  defp decode(word) do
    with true <- byte_size(word) >= 8 and word =~ ~r/\A[A-Za-z0-9+\/]+=*\z/,
         {:ok, text} <- Base.decode64(String.trim_trailing(word, "="), padding: false),
         true <- String.printable?(text) do
      text
    else
      _not_text -> nil
    end
  end
end
