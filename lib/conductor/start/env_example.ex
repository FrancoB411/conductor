defmodule Conductor.Start.EnvExample do
  @moduledoc """
  The names of `.env.example`: the one list of the settings that Conductor reads (dendral/guides `configuration.md`,
  conductor#328). `Conductor.Start` takes them when it compiles, so the env file of the new session gets each one that
  has a value; `test/prod_settings_test.exs` checks the same names against the code.

  A name is the start of a line, before `=` or a space, or after `# ` and before `=`: an optional setting that
  `.env.example` lists commented out. Any other comment is no name.
  """

  @example Path.expand("../../../.env.example", __DIR__)
  @external_resource @example
  @text File.read!(@example)

  @doc "The names of the repo's `.env.example`, read when this module compiles, in the order of its lines, each once."
  @spec names() :: [String.t()]
  def names do
    @text
    |> String.split("\n")
    |> Enum.map(&name/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  @doc "The name of one line of a `.env.example`, or nil when the line names none."
  @spec name(String.t()) :: String.t() | nil
  def name(line) do
    case Regex.run(~r/^(?:#\s*)?([A-Z][A-Z0-9_]*)=/, line) ||
           Regex.run(~r/^([A-Z][A-Z0-9_]*)(?:\s|\z)/, line) do
      [_, name] -> name
      nil -> nil
    end
  end
end
