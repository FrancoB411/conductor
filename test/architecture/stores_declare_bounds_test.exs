defmodule Conductor.Architecture.StoresDeclareBoundsTest do
  @moduledoc """
  The source that owns each store declares its maximum size and its remover beside the store
  (guides/architecture/capacity.md, rules 1-4; conductor#196). A declaration is a `**Bound:**` paragraph and a
  `**Remover:**` paragraph in the source: the moduledoc of a module, or a comment of a script or a config file.

  The test finds each store, and names each one that no source declares:

  - **Each table of the database.** The module that declares a table names it in backticks beside the declaration.
    A table that no module owns any more, as it waits for the Contract Card that drops it, is declared by the
    comments of the migration that made it. The declaration of a table also has a `**Home:**` paragraph: the place
    where its data truly lives (conductor#591; guides/architecture/loop-and-state.md, section 4).
    `Conductor.Runtime.Storage.TableHomes` holds this check.
  - **Each module of lib/ that writes a file or a folder**: it calls a `File` or `:file` function that writes, opens
    a `:dets` table or a `:disk_log`, or runs `git clone`. That module declares the files it writes.
  - **Each script of priv/ that sends output into a file** with a shell redirect, such as a log. The script declares
    the file in its comments.
  - **Each config file that gives Logger a file**: a handler with a file, a `:logger_disk_log_h` handler, or
    `LoggerFileBackend`. The config file declares the log in its comments.
  """

  use Conductor.DataCase, async: true

  alias Conductor.Runtime.Storage.TableHomes

  # The `File` and `:file` functions that make or change a file or a folder, a `:dets` table, a `:disk_log`, and the
  # `git clone` of a command of `ClaudeCode.Programs`.
  @module_writes ~r/\bFile\.(write|cp|cp_r|rename|mkdir|mkdir_p|touch|open|ln|ln_s|stream)!?\(|:file\.(write_file|open|copy|rename|make_dir)\(|:dets\.open_file\(|:disk_log\.open\(|\{:git, \["clone"/

  # A shell redirect into a file: `>`, `>>` or `4>>`, but not into another file descriptor (`>&2`) or /dev/null.
  @script_writes ~r/(?<![-=<>|])\d*>>?\s*(?!&|\/dev\/null)["'$\w.\/~]/

  # A Logger handler or backend that writes a file: a handler config with `file:` or `type: {:file, _}`.
  @config_writes ~r/:logger_disk_log_h|LoggerFileBackend|type:\s*\{:file,|config:\s*\[[^\]]*\bfile:/

  @doc "True when `source` holds a declaration: a `**Bound:**` and a `**Remover:**`."
  def declares?(source), do: source =~ "**Bound:**" and source =~ "**Remover:**"

  @doc "True when `source`, the text of the file `file`, writes a store."
  def writes?(file, source) do
    case Path.extname(file) do
      ".ex" -> source =~ @module_writes
      ".sh" -> code(source) =~ @script_writes
      ".exs" -> code(source) =~ @config_writes
    end
  end

  # The lines of a script or a config file that are not comments.
  defp code(source),
    do: source |> String.split("\n") |> Enum.reject(&(&1 =~ ~r/^\s*#/)) |> Enum.join("\n")

  defp sources(pattern), do: for(file <- Path.wildcard(pattern), do: {file, File.read!(file)})

  defp writers do
    for pattern <- ["lib/**/*.ex", "priv/**/*.sh", "config/*.exs"],
        {file, source} <- sources(pattern),
        writes?(file, source),
        do: {file, source}
  end

  test "a module of lib/, or the migration of a table that no module owns, declares each table, and names it" do
    tables = TableHomes.tables()
    undeclared = TableHomes.undeclared(tables, TableHomes.sources())

    assert "oban_jobs" in tables
    # conductor#615 dropped merge_times, so no migration needs to declare it any more.
    refute "merge_times" in tables
    # conductor#546 dropped card_states.
    refute "card_states" in tables

    assert undeclared == [], TableHomes.message(undeclared)
  end

  test "each module, script or config file that writes a file, a folder or a log declares its bound and its remover" do
    writers = for {file, _source} <- writers(), do: file
    undeclared = for {file, source} <- writers(), not declares?(source), do: file

    # The output of a copy of Conductor: a shell redirect of a script of priv/. Its server log: a Logger file handler.
    assert "priv/adapters/shell/start-copy.sh" in writers
    assert "config/runtime.exs" in writers

    assert undeclared == [],
           "These files write a store, and declare no bound and no remover " <>
             "(guides/architecture/capacity.md):\n" <> Enum.join(undeclared, "\n")
  end

  # The declaration of `oban_jobs` names Oban's Pruner as a remover (ObanUniqueJob's moduledoc).
  test "Oban runs its Pruner" do
    assert Keyword.has_key?(Application.fetch_env!(:conductor, Oban), :pruner)
  end

  test "declares?/1 needs both parts, TableHomes.declares?/1 needs the home too, and writes?/2 finds each write" do
    assert declares?("**Bound:** 7 files.\n\n**Remover:** each Deploy.")
    refute TableHomes.declares?("**Bound:** 7 rows.\n\n**Remover:** each Deploy.")

    assert TableHomes.declares?(
             "**Bound:** 7 rows.\n\n**Remover:** each Deploy.\n\n**Home:** Gitea."
           )

    refute declares?("**Bound:** 7 files.")
    refute declares?("Size: 7 files. The remover: each Deploy.")

    assert writes?("a.ex", "File.write!(path, text)")
    assert writes?("a.ex", "with :ok <- File.mkdir_p(dir)")
    assert writes?("a.ex", "Enum.into(lines, File.stream!(path))")
    assert writes?("a.ex", ":disk_log.open(name: :log, file: path)")
    assert writes?("a.ex", ~s|{:git, ["clone", "--quiet", source, dir]}|)
    refute writes?("a.ex", "File.read!(path)")
    refute writes?("a.ex", "File.rm_rf!(folder)")

    assert writes?("a.sh", ~s|tail -c "$bytes" "$log" > "$log.1"|)
    assert writes?("a.sh", ~s|exec 4>> "$log"|)
    assert writes?("a.sh", "run >> out.log")
    refute writes?("a.sh", "run > /dev/null 2>&1 3>&-")
    refute writes?("a.sh", "echo $! >&3")
    refute writes?("a.sh", "# it sends <log> to <log>.1")

    assert writes?(
             "a.exs",
             "config :logger, :default_handler, config: [type: {:file, ~c\"app.log\"}]"
           )

    assert writes?("a.exs", "config :logger, backends: [LoggerFileBackend]")

    refute writes?(
             "a.exs",
             "config :logger, :default_handler, config: [type: :standard_io]"
           )

    assert writes?("a.exs", "config :logger, :default_handler, config: [file: ~c\"app.log\"]")
    refute writes?("a.exs", "# LoggerFileBackend would write a file")
  end
end
