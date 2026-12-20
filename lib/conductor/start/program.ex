defmodule Conductor.Start.Program do
  @moduledoc """
  The check of the AI Coding Tool's program at each start (conductor#622). The TechLead, each Engineer and each code
  review run this program, so a Conductor that cannot run it starts no session. `Conductor.Start` runs `check/1` before
  the build, so a failed check leaves the old Conductor running.

  The program is the full path that AI_TOOL_PROGRAM names. With none, it is the default of `:ai_tool_program` in
  `config/config.exs`, the one home of that default, which PATH finds.

  **Bound:** it writes nothing. `--version` runs at most `secs` seconds (`mix conductor.start` gives 30), so a program
  that hangs stops the start, never holds it.
  """

  @doc """
  Runs the program of `env` once with `--version`, for at most `secs` seconds: `:ok`, or `{:error, reason}` that names
  AI_TOOL_PROGRAM and the program.
  """
  @spec check(map(), pos_integer()) :: :ok | {:error, String.t()}
  def check(env, secs) do
    {name, missing} = program(env["AI_TOOL_PROGRAM"])

    case :os.find_executable(to_charlist(name), to_charlist(env["PATH"] || "")) do
      false ->
        {:error,
         "#{missing}. Set AI_TOOL_PROGRAM to the full path of the AI Coding Tool's program (.env.example). " <>
           "Conductor does not start."}

      path ->
        version(to_string(path), secs)
    end
  end

  # The program, and what the start says when it does not run.
  defp program(setting) when setting in [nil, ""] do
    default = Application.fetch_env!(:conductor, :ai_tool_program)
    {default, "AI_TOOL_PROGRAM is not set, and no #{default} on PATH"}
  end

  defp program(setting),
    do: {setting, "AI_TOOL_PROGRAM names #{setting}, and no such program runs"}

  # The program comes from Conductor's settings file or the PATH of the workstation, never from a Card or a user.
  # coreutils `timeout` ends it after `secs` seconds, with exit code 124.
  # sobelow_skip ["CI.System"]
  defp version(path, secs) do
    case System.cmd("timeout", ["#{secs}", path, "--version"], stderr_to_stdout: true) do
      {_out, 0} ->
        :ok

      {_out, 124} ->
        {:error,
         "#{path} --version did not end in #{secs} s. Check AI_TOOL_PROGRAM. Conductor does not start."}

      {out, code} ->
        {:error,
         "#{path} --version exited #{code}: #{String.trim(out)}. Check AI_TOOL_PROGRAM. Conductor does not start."}
    end
  end
end
