defmodule Conductor.Architecture.StoresDeclareBoundsTest do
  @moduledoc """
  The module that owns each store declares its maximum size and its remover beside the store
  (guides/architecture/capacity.md, rules 1-4; conductor#196). A declaration is a `**Bound:**` paragraph and a
  `**Remover:**` paragraph in the module's source, as its moduledoc.

  The test finds two kinds of store, and names each one that no module declares:

  - **Each table of the database.** The module that declares a table names it in backticks beside the declaration.
  - **Each module of lib/ that writes a file or a folder**: it calls a `File` function that writes, or runs
    `git clone`. That module declares the files it writes.
  """

  use Conductor.DataCase, async: true

  # The `File` functions that make or change a file or a folder, and the `git clone` of a Runner command.
  @writes ~r/\bFile\.(write|cp|cp_r|rename|mkdir|mkdir_p|touch|open|ln|ln_s)!?\(|\{:git, \["clone"/

  @doc "True when `source` holds a declaration: a `**Bound:**` and a `**Remover:**`."
  def declares?(source), do: source =~ "**Bound:**" and source =~ "**Remover:**"

  @doc "True when `source` writes a file or a folder."
  def writes?(source), do: source =~ @writes

  defp sources, do: for(file <- Path.wildcard("lib/**/*.ex"), do: {file, File.read!(file)})

  test "a module of lib/ declares each table of the database, and names it" do
    %{rows: rows} =
      Repo.query!("select name from sqlite_master where type = 'table' order by name")

    tables = List.flatten(rows)
    declarations = for {_file, source} <- sources(), declares?(source), do: source

    undeclared =
      for table <- tables,
          not Enum.any?(declarations, &String.contains?(&1, "`#{table}`")),
          do: table

    assert "oban_jobs" in tables
    assert "card_states" in tables

    assert undeclared == [],
           "No module declares the bound and the remover of these tables " <>
             "(guides/architecture/capacity.md):\n" <> Enum.join(undeclared, "\n")
  end

  test "each module of lib/ that writes a file or a folder declares its bound and its remover" do
    undeclared =
      for {file, source} <- sources(), writes?(source), not declares?(source), do: file

    assert undeclared == [],
           "These modules write files, and declare no bound and no remover " <>
             "(guides/architecture/capacity.md):\n" <> Enum.join(undeclared, "\n")
  end

  test "the capacity guide names the jobs table, its bound after 1,000 Card runs and its removers" do
    guide = File.read!("guides/architecture/capacity.md")
    owner = File.read!("lib/conductor/runtime/oban_unique_job.ex")

    assert guide =~ "`oban_jobs`"
    assert guide =~ "After 1,000 Card runs the table holds about 900 jobs"
    assert owner =~ "900 jobs"
    assert guide =~ "the StateKeeper deletes its row and its jobs that ran in one transaction"
    assert guide =~ "Oban's Pruner deletes each job that ran more than 30 days ago"
    assert Application.fetch_env!(:conductor, Oban)[:pruner] == [max_age: {30, :days}]
  end

  test "declares?/1 needs both parts, and writes?/1 finds a write" do
    assert declares?("**Bound:** 7 files.\n\n**Remover:** each Deploy.")
    refute declares?("**Bound:** 7 files.")
    refute declares?("Size: 7 files. The remover: each Deploy.")

    assert writes?("File.write!(path, text)")
    assert writes?("with :ok <- File.mkdir_p(dir)")
    assert writes?(~s|{:git, ["clone", "--quiet", source, dir]}|)
    refute writes?("File.read!(path)")
    refute writes?("File.rm_rf!(folder)")
  end
end
