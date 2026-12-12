defmodule Conductor.Adapters.GitHost.Gitea.PathFilter do
  @moduledoc """
  Tells whether a workflow's `pull_request` event starts on a pull request, by the `paths:` and `paths-ignore:` filters
  of the event and the files that the pull request changes (conductor#449). It applies the rules of Gitea Actions
  (the `workflowpattern` package of nektos/act):

  - `*` matches any signs but `/`; `**` matches any signs; `**/` matches any folders, or none. `\\` takes the next sign
    as it is.
  - A pattern that starts with `!` takes back the match of the patterns before it. The last pattern that matches a
    file decides.
  - `paths:` starts the workflow when at least one changed file matches. `paths-ignore:` starts it when at least one
    changed file does not match. So a pull request that changes no file starts neither.

  It fails closed: when the changed files are not known (`:unknown`), or a filter is no list of texts or holds a
  pattern with `?`, `+` or `[`, the workflow counts as started. Gitea Actions reads those signs as parts of a regular
  expression, which this matcher does not build. Then Conductor keeps its jobs required, and a pull request never
  merges past a job that it did not wait for.

  It compiles no regular expression from a workflow's text. It walks each file once, with the set of places in the
  file that the pattern so far can reach, so no pattern makes it try paths without bound.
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
    signs = file |> String.to_charlist() |> List.to_tuple()

    Enum.reduce(compiled, false, fn {negative?, tokens}, matched ->
      if glob?(tokens, signs), do: not negative?, else: matched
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
    do: with({:ok, tokens} <- tokens(pattern, []), do: {:ok, {true, tokens}})

  defp compile_one(pattern) when is_binary(pattern) and pattern != "",
    do: with({:ok, tokens} <- tokens(pattern, []), do: {:ok, {false, tokens}})

  defp compile_one(_pattern), do: :error

  # The tokens of one glob, in order; `:error` for a sign that Gitea Actions reads as part of a regular expression.
  defp tokens("", acc), do: {:ok, Enum.reverse(acc)}
  defp tokens("**/" <> rest, acc), do: tokens(rest, [:folders | acc])
  defp tokens("**" <> rest, acc), do: tokens(rest, [:any | acc])
  defp tokens("*" <> rest, acc), do: tokens(rest, [:name | acc])
  defp tokens("\\" <> <<sign::utf8, rest::binary>>, acc), do: tokens(rest, [sign | acc])
  defp tokens(<<sign, _rest::binary>>, _acc) when sign in [??, ?+, ?[], do: :error
  defp tokens(<<sign::utf8, rest::binary>>, acc), do: tokens(rest, [sign | acc])

  # True when the tokens match all the signs of the file, a tuple of its characters.
  defp glob?(tokens, signs) do
    size = tuple_size(signs)
    reached = Enum.reduce(tokens, MapSet.new([0]), &step(&1, &2, signs, size))
    MapSet.member?(reached, size)
  end

  # The places in the file after one more token, from the places that the tokens before it reached. Each step reads
  # the file at most once.
  defp step(_token, places, _signs, _size) when places == %MapSet{}, do: places

  # `**` reaches each place from the first reached place to the end.
  defp step(:any, places, _signs, size), do: MapSet.new(Enum.min(places)..size//1)

  # `*` reaches each place that a reached place leads to with no `/` between them.
  defp step(:name, places, signs, size) do
    {reached, _open?} =
      Enum.reduce(0..size//1, {[], false}, fn at, {reached, open?} ->
        open? = MapSet.member?(places, at) or (open? and elem(signs, at - 1) != ?/)
        {if(open?, do: [at | reached], else: reached), open?}
      end)

    MapSet.new(reached)
  end

  # `**/` keeps each reached place, and reaches the place after each `/` with at least one sign after a reached place
  # before it.
  defp step(:folders, places, signs, size) do
    first = Enum.min(places)

    for at <- (first + 1)..(size - 1)//1, elem(signs, at) == ?/, into: places, do: at + 1
  end

  defp step(sign, places, signs, size) do
    for place <- places,
        place < size,
        elem(signs, place) == sign,
        into: MapSet.new(),
        do: place + 1
  end
end
