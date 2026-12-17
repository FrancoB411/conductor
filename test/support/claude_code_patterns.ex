defmodule Conductor.Test.ClaudeCodePatterns do
  @moduledoc """
  Reads the Bash patterns of a Claude Code settings file as Claude Code matches them, for the tests of the tool policy
  (conductor#72, conductor#506): `*` matches any text, and an allow pattern covers a chained line only when it covers
  each simple command of the line.
  """

  @doc "True when the pattern `rule`, such as `Bash(git push *master*)`, matches the whole command `command`."
  @spec matches?(String.t(), String.t()) :: boolean()
  def matches?(rule, command) do
    case Regex.run(~r/\ABash\((.*)\)\z/, rule) do
      [_rule, pattern] ->
        regex = pattern |> Regex.escape() |> String.replace("\\*", ".*")
        Regex.match?(~r/\A#{regex}\z/, command)

      nil ->
        false
    end
  end

  @doc "True when the allow patterns `allow` cover each simple command of the line `line`."
  @spec covers?([String.t()], String.t()) :: boolean()
  def covers?(allow, line),
    do:
      Enum.all?(simple_commands(line), fn command -> Enum.any?(allow, &matches?(&1, command)) end)

  @doc "The simple commands of the line `line`, split at `&&`, `||`, `;` and `|`."
  @spec simple_commands(String.t()) :: [String.t()]
  def simple_commands(line),
    do: line |> String.split(~r/\s*(&&|\|\||;|\|)\s*/) |> Enum.map(&String.trim/1)
end
