defmodule Conductor.Runtime.CommandModules do
  @moduledoc """
  Runs the Command module of each name of `Conductor.Core.CommandNames` (conductor#64). It reads the name and the module
  of each Command from `lib/conductor/commands/` when it compiles (`Conductor.CommandFiles`, conductor#249), and makes
  one static clause of `run/3` for each, so no module is found by its name at run time. It fails to compile when its
  Command modules do not hold exactly the names of that list. ObanUniqueJob calls it for each job it runs.
  """

  use Conductor.CommandFiles, [:modules, :run_off_board, :moves_card, :inputs]

  alias Conductor.Core.CommandNames
  alias Conductor.Scope

  if Enum.sort(Keyword.keys(@command_modules)) != Enum.sort(CommandNames.all()),
    do:
      raise(
        ArgumentError,
        "CommandModules must hold a module for each Command name of CommandNames"
      )

  # Each Command module matches the Scope itself (the Credo check `Conductor.Check.ScopeFirst`).
  @doc """
  Runs the Command module of `name` with `scope`, and with the params that the module reads from the job's `args`
  (`use Conductor.Command`, option `params`). A Command that waits gives `{:snooze, seconds}`, and Oban runs it again
  after that time, such as the notice of an Input while the Engineer works on a turn (conductor#57). A Command that
  stops for a person's decision gives `{:cancel, reason}`, and Oban cancels its job, so it runs no more (conductor#49).
  """
  @spec run(atom(), Scope.t(), map()) ::
          :ok | {:snooze, pos_integer()} | {:cancel, term()} | {:error, term()}
  def run(name, scope, args)

  for {name, module} <- @command_modules do
    def run(unquote(name), scope, args),
      do: unquote(module).run(scope, unquote(module).__params__(args))
  end

  @doc """
  The name of each Command, as `Conductor.Core.CommandNames` lists it: ObanUniqueJob calls it when it compiles, and
  makes one `perform/1` clause for each.
  """
  @spec names() :: [atom()]
  def names, do: CommandNames.all()

  @doc """
  The params that are the input of the Command `name`, as it declares them with `input` (conductor#574): ObanUniqueJob
  keys a fix Command by the hash of its name and these params. None for a Command that declares none.
  """
  @spec inputs(atom()) :: [atom()]
  def inputs(name), do: Keyword.get(@command_inputs, name, [])

  @doc """
  The name of each Command that declares `run_off_board: true`, as its job names it: a removal of its Card from the
  Board does not cancel it. ObanUniqueJob calls it when it compiles.
  """
  @spec run_off_board() :: [String.t()]
  def run_off_board, do: Enum.map(@command_run_off_board, &Atom.to_string/1)

  @doc """
  The name of each Command that declares `moves_card: true`, as its job names it: it moves a Card from one state to the
  next, so its queued job is the Card's Command in flight (conductor#525). `StateKeeper.StopTable` reads it.
  """
  @spec moves_card() :: [String.t()]
  def moves_card, do: Enum.map(@command_moves_card, &Atom.to_string/1)
end
