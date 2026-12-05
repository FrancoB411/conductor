defmodule Conductor.Core.Helpers.Redact do
  @moduledoc """
  Secret redaction (guides/architecture/modules.md, section 5, item 8): replaces each secret in a text with
  `[REDACTED]`, so a text that Conductor shows a Role, such as the end of a build log, holds no secret (conductor#213).

  It finds a secret by its form, not by its value, so it needs no list of secrets:

  - the credentials of an `Authorization` header or a `Bearer` or `Basic` value;
  - the value of a name that says it is a secret: a name that holds `token`, `secret`, `password`, `passwd`, `api_key`,
    `apikey` or `key_base`, before `=` or `:`, as an environment variable, a query parameter or a log line gives it;
  - the password of a URL (`scheme://user:password@host`).

  A secret of no such form, such as a bare random string, stays in the text.
  """

  @mask "[REDACTED]"

  # The words in a name that make its value a secret.
  @names "[A-Za-z0-9_.-]*(?:token|secret|password|passwd|api_?key|key_base)[A-Za-z0-9_.-]*"

  # The rules in a function, not a module attribute: a compiled Regex may not be stored at compile time on OTP 28.
  defp rules,
    do: [
      # A Bearer or Basic credential, in a header or anywhere.
      {~r/\b(Bearer|Basic)\s+[A-Za-z0-9._~+\/=-]+/, "\\1 #{@mask}"},
      # Any other Authorization header value.
      {~r/\b(Authorization\s*:\s*)(?!Bearer\b|Basic\b)[^\s,;]+/i, "\\1#{@mask}"},
      # NAME=value, NAME: value, "name": "value": a secret by its name.
      {Regex.compile!(
         ~s/\\b(#{@names})("?\\s*[=:]\\s*"?)(?!\\[REDACTED\\]|Bearer\\b|Basic\\b)[^\\s"',;&]+/,
         "i"
       ), "\\1\\2#{@mask}"},
      # The password of a URL.
      {~r/(\b[a-z][a-z0-9+.-]*:\/\/[^\s:\/@]+:)[^\s@\/]+@/i, "\\1#{@mask}@"}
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
      Enum.reduce(rules(), text, fn {regex, replacement}, text ->
        Regex.replace(regex, text, replacement)
      end)
end
