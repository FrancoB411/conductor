defmodule Conductor.TermParity do
  @moduledoc """
  The term check (conductor#54, from conductor#209): each Check and each Command of Conductor is a term of the
  ubiquitous language, `guides/ubiquitous-language.md`. A term is a bold name there, such as `**CIGreen**`. A Check
  goes by the last part of its module name; a Command by its name in `Conductor.Core.CommandNames`, written as one
  CamelCase word, such as `MergePullRequest` for `:merge_pull_request`, which is also the last part of its module name.

  `test/architecture/term_parity_test.exs` runs it on this clone.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core, Conductor.FingerprintLists],
    exports: []

  alias Conductor.Core.CommandNames
  alias Conductor.FingerprintLists

  @guide "guides/ubiquitous-language.md"

  @doc "The path of the guide of the ubiquitous language."
  def guide, do: @guide

  @doc "Each Check module and each Command module of the app, each with the term that names it."
  def names do
    checks = for module <- FingerprintLists.checks(), do: {module, last(module)}

    commands =
      for name <- CommandNames.all() do
        term = Macro.camelize(Atom.to_string(name))
        {Module.concat(Conductor.Commands, term), term}
      end

    checks ++ commands
  end

  @doc """
  `:ok`, or `{:error, message}` when the guide's text `text` lacks the term of one of `names`, each a module and its
  term. The message names each such module and its missing term.
  """
  def check(text, names \\ names()) do
    terms = MapSet.new(Regex.scan(~r/\*\*([^*]+)\*\*/, text, capture: :all_but_first), &hd/1)

    case for {module, term} <- names, term not in terms, do: "#{inspect(module)}: #{term}" do
      [] ->
        :ok

      missing ->
        {:error,
         "Each Check and Command is a term of #{@guide}. Write each missing term there in bold:\n" <>
           Enum.join(missing, "\n")}
    end
  end

  defp last(module), do: module |> Module.split() |> List.last()
end
