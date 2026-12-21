defmodule Conductor.Features.Conductor591Test do
  # dendral/conductor#591: the module of each table names the home of its data beside its bound and its remover.
  # The first scenario adds a real table to the sandboxed database, and runs the check of the store test,
  # `Conductor.Runtime.Storage.TableHomes`, on it. The other two scenarios read the files of the repo as a reader
  # opens them.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-591.feature"

  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.TableHomes

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  # Scenario: A table that names no home

  defgiven ~r/^a migration that adds a table, whose module declares a Bound and a Remover but no Home\z/,
           _,
           _ do
    # SQLite runs DDL inside the sandbox's transaction, so the table goes at the end of the test.
    Repo.query!("create table card_591_probes (id integer primary key)")

    module = """
    defmodule Conductor.Runtime.Storage.Probe do
      @moduledoc \"\"\"
      One row of the `card_591_probes` table for each probe.

      **Bound:** 10 rows.

      **Remover:** none is needed.
      \"\"\"
    end
    """

    {:ok, %{table: "card_591_probes", module: module}}
  end

  defwhen ~r/^CI runs the store test\z/, _, %{module: module} do
    undeclared = TableHomes.undeclared(TableHomes.tables(), [module | TableHomes.sources()])
    {:ok, %{undeclared: undeclared}}
  end

  defthen ~r/^the test fails and names the table\z/, _, %{undeclared: undeclared, table: table} do
    # Each real table declares its home, so the new table is the one failure.
    assert undeclared == [table]
    assert TableHomes.message(undeclared) =~ "\n" <> table
  end

  # Scenario: A copy of Gitea names its delete Card

  defgiven ~r/^the table review_scores, which the Owner gives the home "delete"\z/, _, _ do
    {:ok, %{path: "lib/conductor/runtime/storage/review_score.ex"}}
  end

  defwhen ~r/^a reader opens its module\z/, _, %{path: path} do
    source = File.read!(path)
    assert source =~ ~s|schema "review_scores"|
    {:ok, %{home: home(source)}}
  end

  defthen ~r/^the Home paragraph names Gitea as the source and the Card that deletes the table\z/,
          _,
          %{
            home: home
          } do
    assert home =~ "Gitea"
    assert home =~ ~r/delete/i
    assert home =~ ~r/conductor#\d+/
  end

  # Scenario: A link to the red-CI decision record

  defgiven ~r/^a guide that links the decision record of red CI\z/, _, _ do
    links =
      for file <- Path.wildcard("{docs,guides}/**/*.md"),
          [_, target] <-
            Regex.scan(~r/\]\(([^)#]*tell-engineer-on-red-ci\.md)\)/, File.read!(file)),
          do: Path.expand(target, Path.dirname(file))

    assert links != []
    {:ok, %{links: links}}
  end

  defwhen ~r/^a reader opens the link\z/, _, %{links: links} do
    {:ok, %{opened: Enum.map(links, &{Path.basename(&1), File.exists?(&1)})}}
  end

  defthen ~r/^the record opens under its UTC name, and no other record has the number 0020\z/,
          _,
          %{
            opened: opened
          } do
    for {name, exists?} <- opened do
      assert exists?, "the link to #{name} opens no file"
      assert name =~ ~r/^\d{14}-tell-engineer-on-red-ci\.md\z/
    end

    assert Path.wildcard("docs/decisions/0020-*.md") == ["docs/decisions/0020-tool-policy.md"]
  end

  # The `**Home:**` paragraph of a moduledoc: from its mark to the next empty line.
  defp home(source) do
    [_, home] = Regex.run(~r/\*\*Home:\*\*(.*?)\n\s*\n/s, source)
    home
  end
end
