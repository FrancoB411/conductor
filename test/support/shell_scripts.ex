defmodule Conductor.ShellScripts do
  @moduledoc """
  The check that fails the build on a shell script that the Owner did not list (conductor#227). Each new step of
  Conductor is Elixir; a shell script stays only with a line on the allowed list, `config/shell-scripts.allowed`, which
  gives its reason.

  A file is a shell script when its name ends with `.sh`, or when its first line is a shebang of a shell (`sh`, `bash`,
  `dash`, `zsh`, `ksh` or `ash`, also through `env`). The check reads the files that git tracks, and the new files that
  git does not ignore, so a script that is not yet committed fails `mix precommit` too.

  `test/features/conductor_227_test.exs` runs the check on this clone, so `mix test` runs it in `mix precommit` and CI.
  """

  @list "config/shell-scripts.allowed"
  @shells ~w(sh bash dash zsh ksh ash)

  @doc "The path of the allowed list, relative to the root of the clone."
  def list, do: @list

  @doc """
  `:ok`, or `{:error, message}` for the git work tree `dir`. The message names each shell script that is not on the
  allowed list, each line of the list with no reason, and each listed file that is not in the tree, and it names the
  list.
  """
  def check(dir) do
    {listed, unreasoned} = read_list(dir)
    scripts = scripts(dir)

    problems =
      Enum.map(
        scripts -- (Map.keys(listed) ++ unreasoned),
        &"#{&1}: a shell script that is not on #{@list}"
      ) ++
        Enum.map(unreasoned, &"#{@list}: #{&1} has no reason; write it after a #") ++
        Enum.map(
          Map.keys(listed) -- scripts,
          &"#{@list}: #{&1} is not a shell script of the tree"
        )

    case problems do
      [] ->
        :ok

      _ ->
        {:error,
         "Each new step of Conductor is Elixir. Rewrite each script in Elixir, " <>
           "or ask the Owner to add it to #{@list} with its reason:\n" <>
           Enum.join(problems, "\n")}
    end
  end

  @doc "The allowed list of `dir`: a map of each listed path to its reason."
  def listed(dir) do
    {listed, _unreasoned} = read_list(dir)
    listed
  end

  @doc "The shell scripts of the git work tree `dir`, sorted."
  def scripts(dir) do
    {out, 0} = System.cmd("git", ["ls-files", "-co", "--exclude-standard"], cd: dir)

    out
    |> String.split("\n", trim: true)
    |> Enum.uniq()
    |> Enum.filter(&script?(&1, Path.join(dir, &1)))
    |> Enum.sort()
  end

  @doc "Whether the file `name`, at `path`, is a shell script: by its `.sh` name, or by the shebang of a shell."
  def script?(name, path) do
    String.ends_with?(name, ".sh") or shell_shebang?(first_line(path))
  end

  @doc "Whether `line` is the shebang of a shell, such as `#!/bin/sh` or `#!/usr/bin/env -S bash -e`."
  def shell_shebang?("#!" <> command) do
    words = String.split(command)

    program =
      case words do
        [env | rest] -> if Path.basename(env) == "env", do: first_program(rest), else: env
        [] -> ""
      end

    # Enum.member?/2, not `in`: Erlang's cover tool cannot compile the `in` of a list after this case.
    Enum.member?(@shells, Path.basename(program))
  end

  def shell_shebang?(_line), do: false

  defp first_program(words), do: Enum.find(words, "", &(not String.starts_with?(&1, "-")))

  defp first_line(path) do
    case File.open(path, [:read, :binary], &IO.binread(&1, :line)) do
      {:ok, line} when is_binary(line) -> line
      _no_line -> ""
    end
  end

  @doc "Writes `text` to the file `file` of the folder `dir`, and makes its folder: a tree for the tests of the check."
  def write!(dir, file, text) do
    path = Path.join(dir, file)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, text)
  end

  # The lines of the list: `<path>  # <reason>`. A line that starts with # is a comment. Gives the map of each path with
  # a reason to its reason, and the paths with no reason.
  defp read_list(dir) do
    entries = dir |> list_lines() |> Enum.flat_map(&entry/1)
    {reasoned, unreasoned} = Enum.split_with(entries, fn {_path, reason} -> reason != "" end)
    {Map.new(reasoned), Enum.map(unreasoned, &elem(&1, 0))}
  end

  defp list_lines(dir) do
    case File.read(Path.join(dir, @list)) do
      {:ok, text} -> String.split(text, "\n")
      {:error, :enoent} -> []
    end
  end

  defp entry(line) do
    line = String.trim(line)

    cond do
      line == "" or String.starts_with?(line, "#") ->
        []

      String.contains?(line, "#") ->
        [line |> String.split("#", parts: 2) |> Enum.map(&String.trim/1) |> List.to_tuple()]

      true ->
        [{line, ""}]
    end
  end
end
