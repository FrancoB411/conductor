defmodule Conductor.Runtime.Storage.TableHomes do
  @moduledoc """
  Finds each table of Conductor's database that no source declares in full (conductor#591).

  A full declaration of a table is a `**Bound:**`, a `**Remover:**` and a `**Home:**` paragraph in one source, which
  names the table in backticks (guides/architecture/capacity.md, guides/architecture/loop-and-state.md section 4). The
  source is the moduledoc of a module of lib/, or the comments of the migration of a table that no module owns.

  `test/architecture/stores_declare_bounds_test.exs` runs the check on the real database, and the test of
  conductor#591 runs it on a table that a test adds.

  It lives in `test/`, but its name is in the `Conductor.Runtime` boundary, as `Conductor.Runtime.Storage.FullRuns` is:
  the Boundary compiler lets only that boundary call `Repo`.
  """

  alias Conductor.Runtime.Storage.Repo

  @doc "True when `source` declares the bound, the remover and the home of a table."
  def declares?(source),
    do: source =~ "**Bound:**" and source =~ "**Remover:**" and source =~ "**Home:**"

  @doc "The name of each table of the database, in name order."
  def tables do
    %{rows: rows} =
      Repo.query!("select name from sqlite_master where type = 'table' order by name")

    List.flatten(rows)
  end

  @doc "The text of each module of lib/ and of each migration."
  def sources do
    for pattern <- ["lib/**/*.ex", "priv/repo/migrations/*.exs"],
        file <- Path.wildcard(pattern),
        do: File.read!(file)
  end

  @doc "Each table of `tables` that no source of `sources` names in a full declaration."
  def undeclared(tables, sources) do
    declarations = Enum.filter(sources, &declares?/1)

    for table <- tables,
        not Enum.any?(declarations, &String.contains?(&1, "`#{table}`")),
        do: table
  end

  @doc "The failure message of the store test for the tables of `undeclared`."
  def message(undeclared) do
    "No module declares the bound, the remover and the home of these tables " <>
      "(guides/architecture/capacity.md, guides/architecture/loop-and-state.md):\n" <>
      Enum.join(undeclared, "\n")
  end
end
