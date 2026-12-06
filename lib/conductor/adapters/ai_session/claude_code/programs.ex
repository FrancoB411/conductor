defmodule Conductor.Adapters.AISession.ClaudeCode.Programs do
  @moduledoc """
  Runs the commands of the Claude Code Engineer (`ai_session/claude_code.ex`). Each command is a program and its argument
  list, with no shell, so no part of a Card's name runs as a command.

  A command of a Card's Linux user (`ClaudeCode.CardUser`, conductor#107) is `{:as, sudo_args, command}`: `sudo` runs
  the program of `command`, by its full path on the PATH of Conductor, with `sudo_args` before it, from the folder `/`.
  An error names the program of `command`, not `sudo`.
  """

  @typedoc """
  One command: the program (`git`, `tmux`, `sudo` or another, found on the `PATH`) and its arguments, or a command that
  a Card's Linux user runs through `sudo`.
  """
  @type command :: {atom(), [String.t()]} | {:as, [String.t()], {atom(), [String.t()]}}

  @doc "The output of `command`, or an error that names its program, its exit code and its output."
  @spec run(command()) :: {:ok, String.t()} | {:error, {atom(), non_neg_integer(), String.t()}}
  # Each program is an atom of this module's callers, never text of a Card or a user.
  # sobelow_skip ["CI.System"]
  def run({:as, sudo_args, {program, args}}),
    do:
      result(
        program,
        System.cmd("sudo", sudo_args ++ [path(program) | args], stderr_to_stdout: true, cd: "/")
      )

  # sobelow_skip ["CI.System"]
  def run({program, args}),
    do: result(program, System.cmd(Atom.to_string(program), args, stderr_to_stdout: true))

  @doc "The full path of `program` on the PATH of Conductor; its name when the PATH has none."
  @spec path(atom()) :: String.t()
  def path(program),
    do: System.find_executable(Atom.to_string(program)) || Atom.to_string(program)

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
