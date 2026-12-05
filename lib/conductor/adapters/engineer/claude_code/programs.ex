defmodule Conductor.Adapters.Engineer.ClaudeCode.Programs do
  @moduledoc """
  Runs the `git` and `tmux` commands of the Claude Code Engineer (`engineer/claude_code.ex`). Each command is a program
  and its argument list, with no shell, so no part of a Card's name runs as a command.
  """

  @typedoc "One command: the program (`git` or `tmux`, found on the `PATH`) and its arguments."
  @type command :: {:git | :tmux, [String.t()]}

  @doc "The output of `command`, or an error that names its program, its exit code and its output."
  @spec run(command()) :: {:ok, String.t()} | {:error, {atom(), non_neg_integer(), String.t()}}
  def run({:git, args}), do: result(:git, System.cmd("git", args, stderr_to_stdout: true))
  def run({:tmux, args}), do: result(:tmux, System.cmd("tmux", args, stderr_to_stdout: true))

  @doc """
  Runs `commands` in order, with a pause of `pause` milliseconds before each command after the first, and stops at the
  first that fails.
  """
  @spec run_all([command()], non_neg_integer()) :: :ok | {:error, term()}
  def run_all(commands, pause \\ 0) do
    commands
    |> Enum.with_index()
    |> Enum.reduce_while(:ok, fn {command, index}, :ok ->
      if index > 0, do: Process.sleep(pause)

      case run(command) do
        {:ok, _out} -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  @doc """
  True when `check` gives true within `limit` milliseconds; it asks at once, then after each pause of `every`
  milliseconds. False when the limit ends first.
  """
  @spec wait_until((-> boolean()), integer(), pos_integer()) :: boolean()
  def wait_until(check, limit, every) do
    cond do
      check.() ->
        true

      limit <= 0 ->
        false

      true ->
        Process.sleep(min(every, limit))
        wait_until(check, limit - every, every)
    end
  end

  defp result(_program, {out, 0}), do: {:ok, out}
  defp result(program, {out, code}), do: {:error, {program, code, String.trim(out)}}
end
