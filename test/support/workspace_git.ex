defmodule Conductor.WorkspaceGit do
  @moduledoc """
  A test writes only inside its own tmp folder, never into the workspace repo (conductor#385). In CI, the coverage step
  compares with git history after the tests ran: a test, or a tool that a test starts, that changes the repo of the
  workspace breaks that compare. Playwright did so with a shallow fetch of master, and diff-cover then found no merge
  base.

  `test/test_helper.exs` calls `guard/1` on the workspace: each `mix test` reads the git state of the workspace at its
  start and again after its last test, and fails the run, with each change named, when the two differ. The state is
  HEAD, every ref, and the shallow file of the repo.
  """

  @doc """
  The git state of the repo of `dir`: `%{head: ..., refs: ..., shallow: ...}`, or nil when `dir` is in no git repo.
  `refs` is the set of lines `<ref> <commit>`. `shallow` is the text of the shallow file, or nil when the repo has the
  full history.
  """
  def state(dir) do
    case git(dir, ["rev-parse", "--absolute-git-dir"]) do
      {:ok, git_dir} ->
        %{
          head: ok!(git(dir, ["rev-parse", "--verify", "--quiet", "HEAD"])),
          refs: refs(dir),
          shallow: read(Path.join(git_dir, "shallow"))
        }

      :error ->
        nil
    end
  end

  @sentences [
    head: "a test moved HEAD",
    refs: "a test changed the refs",
    shallow: "a test changed the shallow file (a shallow fetch cuts the history)"
  ]

  @doc "Each part of the git state that differs from `before` to `now`, as a sentence; [] when none differs."
  def changes(before, now) do
    {before, now} = {before || %{}, now || %{}}

    for {key, sentence} <- @sentences,
        before[key] != now[key],
        do: "#{sentence}: #{show(key, before[key], now[key])}"
  end

  # The refs: only each line that one side lacks. HEAD and the shallow file: both values.
  defp show(:refs, before, now) do
    {before, now} = {before || MapSet.new(), now || MapSet.new()}
    gone = before |> MapSet.difference(now) |> Enum.map(&("-" <> &1))
    new = now |> MapSet.difference(before) |> Enum.map(&("+" <> &1))
    Enum.join(gone ++ new, ", ")
  end

  defp show(_key, before, now), do: "#{inspect(before)} -> #{inspect(now)}"

  @doc """
  Reads the git state of `dir` now, and after the last test of the run fails the run when it changed. Call it once,
  from the test helper.
  """
  def guard(dir) do
    before = state(dir)

    ExUnit.after_suite(fn _result ->
      case changes(before, state(dir)) do
        [] -> :ok
        changes -> fail(dir, changes)
      end
    end)
  end

  defp fail(dir, changes) do
    IO.puts(:stderr, """

    The tests changed the git repo of #{dir}. A test writes only inside its own tmp folder (conductor#385):
    #{Enum.map_join(changes, "\n", &("- " <> &1))}
    """)

    System.at_exit(fn _status -> exit({:shutdown, 1}) end)
  end

  defp git(dir, args) do
    case System.cmd("git", args, cd: dir, stderr_to_stdout: true) do
      {out, 0} -> {:ok, String.trim(out)}
      {_out, _code} -> :error
    end
  end

  defp refs(dir) do
    {:ok, out} = git(dir, ["for-each-ref", "--format=%(refname) %(objectname)"])
    out |> String.split("\n", trim: true) |> MapSet.new()
  end

  defp ok!({:ok, out}), do: out
  defp ok!(:error), do: nil

  defp read(path) do
    case File.read(path) do
      {:ok, text} -> text
      {:error, :enoent} -> nil
    end
  end
end
