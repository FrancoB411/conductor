defmodule Conductor.Core.Helpers.Redact do
  @moduledoc """
  Secret redaction (guides/architecture/modules.md, section 5, item 8): replaces each secret in a text with
  `[REDACTED]`, so a text that Conductor shows a Role, such as the end of a build log, holds no secret (conductor#213).

  It finds a secret by its form, not by its value, so it needs no list of secrets:

  - the whole value of an `Authorization` header, up to the end of the line or the closing quote (conductor#743). The
    value can be one word, `Bearer` and a secret, or `token` and a secret as Gitea takes it. The header can also be
    an entry of an Elixir map or list, or of a JSON object, with its name in quotes (conductor#756);
  - the credential of a `Bearer` or `Basic` value anywhere else;
  - the value of a name that says it is a secret, before `=`, `:` or the `=>` of an Elixir map. Such a name holds
    `token`, `secret`, `password`, `passwd`, `api_key`, `apikey` or `key_base`. A value in quotes can hold spaces;
  - the password of a URL (`scheme://user:password@host`).

  Each quote can have backslashes before it, as in a string that Elixir inspects, once or twice. A value in quotes ends
  at its own closing quote, never at an escaped quote inside it (conductor#756).

  A secret of no such form, such as a bare random string, stays in the text. A reference to another variable after a
  secret name, `$NAME` or `${NAME}`, is no value, so it stays too (conductor#518).

  `hide_secrets` of `scripts/conductor` holds the same forms in the shell, for a start with no Elixir.
  test/conductor/conductor_command_test.exs runs both on the same lines and asks for the same result. The shell filter
  hides more of a rare line: the text after a closing quote of a header, a reference to another variable, an empty
  value in quotes, and the word `Bearer` of a value with no quotes after a secret name.

  `scan/2` finds the same forms, and each session path, and names each form that it finds, never the text found: the
  hooks of a session refuse a reply or flag a tool output with it (conductor#226).
  """

  @mask "[REDACTED]"

  # The rules in a function, not a module attribute: a compiled Regex may not be stored at compile time on OTP 28.
  # Each rule has the name that `scan/2` gives for it. The flag `x` lets a rule stand on more than one line.
  #
  # A value in quotes (conductor#756) opens with n backslashes and a quote: n is 0 in a plain text, 1 in an inspected
  # string and 3 in a string that is inspected twice. The groups `e` and `q` hold the two. Inside the value, 2n+1
  # backslashes before the quote are an escaped quote, and 2n+2 backslashes are an escaped backslash. The value ends at
  # its quote with n backslashes. The loops are possessive, so a search never takes an escaped quote as the end.
  defp rules,
    do: [
      # The value of an Authorization header (conductor#743). After the word comes one of three forms:
      #   1. the colon, when a quote opens the whole header: the value goes up to the closing quote;
      #   2. the colon, with no quote: the value goes up to the end of the line, since it can hold more than one word;
      #   3. the end of a quoted name with `:` or `=>`, a bare name with `=>`, or the comma of an entry
      #      `{"authorization", "value"}`: the value is the next text in quotes, or the next word with its scheme.
      # The comma needs the bracket before the name, so a list of words in a sentence stays. An empty header never
      # takes the next line. The rule is first, so it hides the name `Bearer` too. A value that is hidden already is no
      # secret. The pattern starts with the word and then looks back: a start with a lookbehind makes the search of a
      # long text slower.
      {"the value of an Authorization header", ~r/(Authorization(?>
            (?|(?<=(\\{3})(["'])Authorization)|(?<=(\\)(["'])Authorization)|(?<=()(["'])Authorization))
              \s*:[^\S\n]*+
          | (?<=\bAuthorization)\s*:[^\S\n]*+
          | (?:\\*+["']\s*(?>=>|:)
            | \s*(?>=>)
            | (?<=[\[{]["']Authorization|[\[{]~c["']Authorization|[\[{]\\["']Authorization|[\[{]\\{3}["']Authorization)
              \\*+["']\s*,(?=\s*(?:\[|~c)*+\\*+["'])
            )\s*+(?:(?:\[|~c)++(?=\\*+["']))?+(?<entry>)
          ))
          (?!\\*+["']?(?:(?:Bearer|Basic|token)\s+)?(?:\[|~c)++REDACTED\])
          (?(3)(?>[^\\"'\n]++|\\\2(?:\\\2|\2\3)|(?!\\*+\3).)++
          |(?(entry)
              (?:(?<e>\\*+)(?<q>["'])(?>[^\\"'\n]++|\\\g{e}(?:\\\g{e}|\g{e}\g{q})|(?!\\*+\g{q}).)++(?:\g{e}\g{q})?
                |(?!\\*+["'])(?:(?:Bearer|Basic|token)[^\S\n]+)?[^\s"',;&]+)
            |.+))/xi, "\\1#{@mask}"},
      # NAME=value, NAME: value, "name": "value", "name" => "value": a secret by its name, a name that holds one of the
      # secret words. A value in quotes goes with its quotes and its spaces; with no closing quote it ends as a value
      # with no quotes does. The `=>` is atomic, so its `>` is never read as a value (conductor#743).
      # A whole reference to another variable, `$NAME` or `${NAME}`, holds no value, so the rule skips it
      # (conductor#518); a value that only starts with `$`, such as a hash `$2b$12$...`, stays a value.
      # The rule is before the one of a credential: that one ends at an escaped quote, and this one hides the whole
      # value in quotes. A `Bearer` value with no quotes is left for the next rule.
      {"the value of a secret name",
       ~r/((?:token|secret|password|passwd|api_?key|key_base)[A-Za-z0-9_.-]*(?:\\*+["'])?+\s*(?>=>|[=:])\s*+
            (?:(?:\[|~c)++(?=\\*+["']))?+)
          (?!\\*+["']?(?:(?:(?:Bearer|Basic)\s+)?(?:\[|~c)++REDACTED\]
            |\$(?:[A-Za-z_][A-Za-z0-9_]*|\{[A-Za-z_][A-Za-z0-9_]*\})(?!\\*+[^\s"',;&\\]))
            |(?:Bearer|Basic)\b)
          (?:(?<e>\\*+)(?<q>["'])
              (?:(?>[^\\"'\n]++|\\\g{e}(?:\\\g{e}|\g{e}\g{q})|(?!\\*+\g{q}).)++\g{e}\g{q}
                |(?>\\\g{e}(?:\\\g{e}|\g{e}\g{q})|[^\s"',;&\\]++|\\)++)
            |(?!\\*+["'])[^\s"',;&]+)/xi, "\\1#{@mask}"},
      # A Bearer or Basic credential anywhere else: a word with a digit or a sign inside it, so the prose
      # "Basic tests pass." holds none.
      {"a Bearer or Basic credential",
       ~r/\b(Bearer|Basic)\s+[A-Za-z0-9._~+\/=-]*[0-9._~+\/=-][A-Za-z0-9._~+\/=-]*[A-Za-z0-9=]/,
       "\\1 #{@mask}"},
      # The password of a URL.
      {"the password of a URL", ~r/(\b[a-z][a-z0-9+.-]*:\/\/[^\s:\/@]+:)[^\s@\/]+@/i,
       "\\1#{@mask}@"}
    ]

  @doc ~S"""
  `text` with each secret replaced by `[REDACTED]`.

      iex> Conductor.Core.Helpers.Redact.redact("curl -H 'Authorization: Bearer abc.def'")
      "curl -H 'Authorization: [REDACTED]'"
      iex> Conductor.Core.Helpers.Redact.redact(~s(%{"token" => "t0k", "id" => 7}))
      ~s(%{"token" => [REDACTED], "id" => 7})
      iex> Conductor.Core.Helpers.Redact.redact(~S([{"authorization", "token t0\"k"}, {"id", "7"}]))
      ~S([{"authorization", [REDACTED]}, {"id", "7"}])
      iex> Conductor.Core.Helpers.Redact.redact("SECRET_KEY_BASE=xyz PORT=4011")
      "SECRET_KEY_BASE=[REDACTED] PORT=4011"
      iex> Conductor.Core.Helpers.Redact.redact("GET /api?token=t0k&page=2")
      "GET /api?token=[REDACTED]&page=2"
      iex> Conductor.Core.Helpers.Redact.redact("git clone https://bot:pa55@gitea:3000/x.git")
      "git clone https://bot:[REDACTED]@gitea:3000/x.git"
      iex> Conductor.Core.Helpers.Redact.redact("mix compile failed at 3f2a9c1")
      "mix compile failed at 3f2a9c1"
  """
  @spec redact(String.t()) :: String.t()
  def redact(text),
    do:
      Enum.reduce(rules(), text, fn {_name, regex, replacement}, text ->
        Regex.replace(regex, text, replacement)
      end)

  @doc """
  The name of each secret form that `text` holds, and `"a session path"` when it holds one of `session_paths`, in the
  order of the rules; `[]` for a text with none. A name never holds the text that it found, so a message that gives
  the names shows no secret.

      iex> Conductor.Core.Helpers.Redact.scan("GITEA_TOKEN=abc in /home/s/x", ["/home/s"])
      ["the value of a secret name", "a session path"]
      iex> Conductor.Core.Helpers.Redact.scan("mix compile failed at 3f2a9c1", ["/home/s"])
      []
  """
  @spec scan(String.t(), [String.t()]) :: [String.t()]
  def scan(text, session_paths) do
    secrets =
      for {name, regex, _replacement} <- rules(),
          Regex.match?(regex, text),
          do: name

    path =
      if Enum.any?(session_paths, &String.contains?(text, &1)), do: ["a session path"], else: []

    secrets ++ path
  end
end
