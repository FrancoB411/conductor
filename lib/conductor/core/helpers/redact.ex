defmodule Conductor.Core.Helpers.Redact do
  @moduledoc """
  Secret redaction (guides/architecture/modules.md, section 5, item 8): replaces each secret in a text with
  `[REDACTED]`, so a text that Conductor shows a Role, such as the end of a build log, holds no secret (conductor#213).

  It finds a secret by its form, not by its value, so it needs no list of secrets:

  - the credentials of an `Authorization` header or a `Bearer` or `Basic` value;
  - the value of a name that says it is a secret: a name that holds `token`, `secret`, `password`, `passwd`, `api_key`,
    `apikey` or `key_base`, before `=` or `:`, as an environment variable, a query parameter or a log line gives it;
  - the password of a URL (`scheme://user:password@host`).

  A secret of no such form, such as a bare random string, stays in the text. A reference to another variable after a
  secret name, `$NAME` or `${NAME}`, is no value, so it stays too (conductor#518).

  `scan/2` finds the same forms, and each session path, and names each form that it finds, never the text found: the
  hooks of a session refuse a reply or flag a tool output with it (conductor#226).
  """

  @mask "[REDACTED]"

  # The rules in a function, not a module attribute: a compiled Regex may not be stored at compile time on OTP 28.
  # Each rule has the name that `scan/2` gives for it.
  defp rules,
    do: [
      # A Bearer or Basic credential, in a header or anywhere: a word with a digit or a sign inside it, so the prose
      # "Basic tests pass." holds none.
      {"a Bearer or Basic credential",
       ~r/\b(Bearer|Basic)\s+[A-Za-z0-9._~+\/=-]*[0-9._~+\/=-][A-Za-z0-9._~+\/=-]*[A-Za-z0-9=]/,
       "\\1 #{@mask}"},
      # Any other Authorization header value.
      {"the value of an Authorization header",
       ~r/\b(Authorization\s*:\s*)(?!Bearer\b|Basic\b)[^\s,;]+/i, "\\1#{@mask}"},
      # NAME=value, NAME: value, "name": "value": a secret by its name, a name that holds one of the secret words.
      # A whole reference to another variable, `$NAME` or `${NAME}`, holds no value, so the rule skips it
      # (conductor#518); a value that only starts with `$`, such as a hash `$2b$12$...`, stays a value.
      {"the value of a secret name",
       ~r/\b([A-Za-z0-9_.-]*(?:token|secret|password|passwd|api_?key|key_base)[A-Za-z0-9_.-]*)("?\s*[=:]\s*"?)(?!\[REDACTED\]|Bearer\b|Basic\b|\$(?:[A-Za-z_][A-Za-z0-9_]*|\{[A-Za-z_][A-Za-z0-9_]*\})(?![^\s"',;&]))[^\s"',;&]+/i,
       "\\1\\2#{@mask}"},
      # The password of a URL.
      {"the password of a URL", ~r/(\b[a-z][a-z0-9+.-]*:\/\/[^\s:\/@]+:)[^\s@\/]+@/i,
       "\\1#{@mask}@"}
    ]

  @doc """
  `text` with each secret replaced by `[REDACTED]`.

      iex> Conductor.Core.Helpers.Redact.redact("curl -H 'Authorization: Bearer abc.def'")
      "curl -H 'Authorization: Bearer [REDACTED]'"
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
