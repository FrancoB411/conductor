defmodule Conductor.Core.CommandNames do
  @moduledoc """
  The one list of Command names (conductor#64). The CommandPicker picks a Command only by a name of this list, and
  ObanUniqueJob runs the Command module of each name through `Conductor.Runtime.CommandModules`, which fails to
  compile when its Command modules do not hold exactly these names.

  The list holds the name that each Command module of `lib/conductor/commands/` declares (`use Conductor.Command, name:
  ...`), read from the source when this module compiles (`Conductor.CommandFiles`, conductor#249). So a new Command is
  one new file, and this module names no Command.
  """

  use Conductor.CommandFiles, [:names]

  @doc "The name of each Command."
  @spec all() :: [atom()]
  def all, do: @command_names

  @doc """
  `name`, when a Command module declares it; it raises otherwise, and names `name`. The CommandPicker calls it when it
  compiles, so a name that no Command module declares fails the build.
  """
  @spec name!(atom()) :: atom()
  def name!(name) when name in @command_names, do: name

  def name!(name),
    do: raise(ArgumentError, "no Command module declares the Command name #{inspect(name)}")
end
