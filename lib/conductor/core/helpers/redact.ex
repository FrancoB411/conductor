defmodule Conductor.Core.Helpers.Redact do
  @moduledoc """
  Secret redaction (guides/architecture/modules.md, section 5, item 8): replaces each secret in a text with
  `[REDACTED]`, so a text that Conductor shows a Role, such as the end of a build log, holds no secret (conductor#213).

  It finds a secret by its form, not by its value, so it needs no list of secrets:

  - the whole value of an `Authorization` header, up to the end of the line or the closing quote, whether it is one
    word, `Bearer` and a secret, or `token` and a secret as Gitea takes it (conductor#743);
  - the credential of a `Bearer` or `Basic` value anywhere else;
  - the value of a name that says it is a secret: a name that holds `token`, `secret`, `password`, `passwd`, `api_key`,
    `apikey` or `key_base`, before `=`, `:` or the `=>` of an Elixir map, as an environment variable, a query
    parameter, a log line or an error of Elixir gives it. A value in quotes can hold spaces;
  - the password of a URL (`scheme://user:password@host`).

  A secret of no such form, such as a bare random string, stays in the text. A reference to another variable after a
  secret name, `$NAME` or `${NAME}`, is no value, so it stays too (conductor#518).

  `hide_secrets` of `scripts/conductor` holds the same forms in the shell, for a start with no Elixir:
  test/conductor/conductor_command_test.exs runs both on the same lines and asks for the same result. That one hides
  more of a rare line: the text after a closing quote of a header, and a reference to another variable.

  `scan/2` finds the same forms, and each session path, and names each form that it finds, never the text found: the
  hooks of a session refuse a reply or flag a tool output with it (conductor#226).
  """

  @mask "[REDACTED]"

  # The rules in a function, not a module attribute: a compiled Regex may not be stored at compile time on OTP 28.
  # Each rule has the name that `scan/2` gives for it.
  defp rules,
    do: [
      # The whole value of an Authorization header: up to the closing quote when a quote opens the header, else up to
      # the end of the line, since a value can hold more than one word (conductor#743). It is first, so it hides the
      # name `Bearer` too. A value that is hidden already is no secret. The pattern starts with the word and then looks
      # back for the quote: a start with a lookbehind makes the search of a long text slower.
      {"the value of an Authorization header",
       ~r/(Authorization(?>(?<=(["'])Authorization)|(?<=\bAuthorization))\s*:\s*+)(?!(?:(?:Bearer|Basic|token)\s+)?\[REDACTED\])(?(2)(?:(?!\2).)+|.+)/i,
       "\\1#{@mask}"},
      # A Bearer or Basic credential anywhere else: a word with a digit or a sign inside it, so the prose
      # "Basic tests pass." holds none.
      {"a Bearer or Basic credential",
       ~r/\b(Bearer|Basic)\s+[A-Za-z0-9._~+\/=-]*[0-9._~+\/=-][A-Za-z0-9._~+\/=-]*[A-Za-z0-9=]/,
       "\\1 #{@mask}"},
      # NAME=value, NAME: value, "name": "value", "name" => "value": a secret by its name, a name that holds one of the
      # secret words. A value in quotes goes with its quotes and its spaces. The `=>` is atomic, so its `>` is never
      # read as a value (conductor#743).
      # A whole reference to another variable, `$NAME` or `${NAME}`, holds no value, so the rule skips it
      # (conductor#518); a value that only starts with `$`, such as a hash `$2b$12$...`, stays a value.
      {"the value of a secret name",
       ~r/((?:token|secret|password|passwd|api_?key|key_base)[A-Za-z0-9_.-]*"?\s*(?>=>|[=:])\s*+)(?!["']?(?:\[REDACTED\]|Bearer\b|Basic\b|\$(?:[A-Za-z_][A-Za-z0-9_]*|\{[A-Za-z_][A-Za-z0-9_]*\})(?![^\s"',;&])))(?:"[^"\n]+"|'[^'\n]+'|["']?[^\s"',;&]+)/i,
       "\\1#{@mask}"},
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
