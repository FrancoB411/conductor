defmodule Conductor.Adapters.GitHost.Gitea.PathFilter do
  @moduledoc """
  Tells whether a workflow's `pull_request` event starts on a pull request, by the `paths:` and `paths-ignore:` filters
  of the event and the files that the pull request changes (conductor#449). It applies the rules of Gitea Actions
  (the `workflowpattern` package of nektos/act):

  - `*` matches any signs but `/`; `**` matches any signs; `**/` matches any folders, or none.
  - `?` and `+` after a sign repeat it, as in a regular expression; `[...]` matches one sign of the set; `\\` takes the
    next sign as it is.
  - A pattern that starts with `!` takes back the match of the patterns before it. The last pattern that matches a
    file decides.
  - `paths:` starts the workflow when at least one changed file matches. `paths-ignore:` starts it when at least one
    changed file does not match. So a pull request that changes no file starts neither.

  It fails closed: when the changed files are not known (`:unknown`), or a filter is no list of texts or holds a
  pattern that is no valid expression, the workflow counts as started. Then Conductor keeps its jobs required, and a
  pull request never merges past a job that it did not wait for.
  """

  @typedoc "The files that the pull request changes, or `:unknown` when Conductor could not read them."
  @type files :: [String.t()] | :unknown

  @doc """
  True when the `pull_request` event `event` (its map, or nil) starts its workflow on a pull request that changes
  `files`.
  """
  @spec runs?(map() | nil, files()) :: boolean()
  def runs?(_event, :unknown), do: true

  def runs?(event, files) when is_map(event) do
    passes?(event, "paths", files, &Enum.any?/2) and
      passes?(event, "paths-ignore", files, &not_all?/2)
  end

  def runs?(_event, _files), do: true

  # `paths` needs a matched file; `paths-ignore` needs a file that is not matched.
  defp passes?(event, key, files, rule) do
    case Map.fetch(event, key) do
      :error ->
        true

      {:ok, patterns} ->
        case compile(patterns) do
          {:ok, compiled} -> rule.(files, &matches?(compiled, &1))
          :error -> true
        end
    end
  end

  defp not_all?(files, matched?), do: not Enum.all?(files, matched?)

  # The last pattern that matches the file decides: a match of a `!` pattern takes the match back.
  defp matches?(compiled, file) do
    Enum.reduce(compiled, false, fn {negative?, regex}, matched ->
      if Regex.match?(regex, file), do: not negative?, else: matched
    end)
  end

  defp compile(patterns) when is_list(patterns) and patterns != [] do
    Enum.reduce_while(patterns, {:ok, []}, fn pattern, {:ok, compiled} ->
      case compile_one(pattern) do
        {:ok, one} -> {:cont, {:ok, compiled ++ [one]}}
        :error -> {:halt, :error}
      end
    end)
  end

  defp compile(_patterns), do: :error

  defp compile_one("!" <> pattern) when pattern != "",
    do: with({:ok, regex} <- regex(pattern), do: {:ok, {true, regex}})

  defp compile_one(pattern) when is_binary(pattern) and pattern != "",
    do: with({:ok, regex} <- regex(pattern), do: {:ok, {false, regex}})

  defp compile_one(_pattern), do: :error

  @doc """
  The regular expression of one glob `pattern`, by the rules of Gitea Actions; `:error` when the pattern gives no valid
  expression.

      iex> {:ok, regex} = Conductor.Adapters.GitHost.Gitea.PathFilter.regex("test/visual/**")
      iex> Regex.match?(regex, "test/visual/landing.spec.mjs")
      true
  """
  @spec regex(String.t()) :: {:ok, Regex.t()} | :error
  def regex(pattern) do
    case Regex.compile("^" <> translate(pattern, "") <> "$") do
      {:ok, regex} -> {:ok, regex}
      {:error, _reason} -> :error
    end
  end

  defp translate("", acc), do: acc
  defp translate("**/" <> rest, acc), do: translate(rest, acc <> "(.+/)?")
  defp translate("**" <> rest, acc), do: translate(rest, acc <> ".*")
  defp translate("*" <> rest, acc), do: translate(rest, acc <> "[^/]*")
  defp translate("\\" <> <<sign::utf8, rest::binary>>, acc), do: translate(rest, acc <> escape(sign))

  defp translate(<<sign, rest::binary>>, acc) when sign in [?+, ??] and acc != "",
    do: translate(rest, acc <> <<sign>>)

  defp translate("[" <> rest, acc) do
    case String.split(rest, "]", parts: 2) do
      [set, after_set] -> translate(after_set, acc <> "[" <> set <> "]")
      [_no_end] -> translate(rest, acc <> "\\[")
    end
  end

  defp translate(<<sign::utf8, rest::binary>>, acc), do: translate(rest, acc <> escape(sign))

  defp escape(sign), do: Regex.escape(<<sign::utf8>>)
end
