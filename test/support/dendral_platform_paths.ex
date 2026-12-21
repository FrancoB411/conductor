defmodule Conductor.DendralPlatformPaths do
  @moduledoc """
  The check that no file of Conductor names a path of Dendral-Platform (conductor#623): no line of `lib/`, `config/`,
  `priv/` or `guides/` names the scripts folder of a Dendral-Platform clone, or Zellij, the terminal of the old
  harness. Conductor ships each file that it gives a Card user, and runs the TechLead in tmux. The check names each
  file and line that breaks the rule.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare, top_level?: true, deps: [{Conductor, :compile}], exports: []

  @folders ~w(lib config priv guides)
  @forbidden ~r{projects/dendral-platform/scripts|zellij}i

  @doc "Each `path:line` of the folders that names a forbidden word, in order. An empty list passes."
  @spec hits() :: [String.t()]
  def hits do
    for folder <- @folders,
        path <- Path.wildcard(Path.join(folder, "**/*")),
        File.regular?(path),
        {line, number} <- path |> File.read!() |> String.split("\n") |> Enum.with_index(1),
        line =~ @forbidden,
        do: "#{path}:#{number}"
  end
end
