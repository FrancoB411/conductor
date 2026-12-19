defmodule Conductor.CommandFiles do
  @moduledoc """
  Reads the Commands from the files of `lib/conductor/commands/` when a module compiles (conductor#249). So a new
  Command is one new file: no module lists the Command names or the Command modules by hand.

  Each file holds one Command module, and that module declares its name with `use Conductor.Command, name: :<name>`.
  `use Conductor.CommandFiles, parts` reads each file's source as data. For each part of the list `parts`, it sets the
  attribute `@command_<part>` of the caller to that part of each Command, in the order of the file names:

  - `:names`: the name of each Command. `Conductor.Core.CommandNames` reads them; Core may not depend on the Commands
    (guides/architecture/boundary.md), and the source is no module dependency.
  - `:modules`: the name and the module of each Command, as `{name, module}`. `Conductor.Runtime.CommandModules` makes
    one static clause for each of them, so no module is found by its name at run time.
  - `:exports`: the last part of each module name, as the Boundary `exports` of `Conductor.Commands`.
  - `:run_off_board`: the name of each Command that declares `run_off_board: true`, which a removal of its Card from the
    Board does not cancel.
  - `:moves_card`: the name of each Command that declares `moves_card: true`, which moves a Card from one state to the
    next (`StateKeeper.StopTable`, conductor#525).
  - `:tools`: the name and the `tool` option of each Command that declares one, as `{name, tool}`: the MCP tools of the
    API (`Conductor.Inputs.API.Tools`, conductor#311).
  - `:inputs`: the name and the `input` option of each Command that declares one, as `{name, params}`: the params by
    which ObanUniqueJob keys a fix Command (conductor#574).

  It fails the compile when a file holds no Command module with a name, or when two modules declare one Command name
  (`Conductor.CommandFiles.Source`). The caller compiles again when a file of the folder changes, comes or goes.
  """

  alias Conductor.CommandFiles.Source

  @glob Path.expand("commands/*.ex", __DIR__)

  defmacro __using__(parts) do
    files = @glob |> Path.wildcard() |> Enum.sort()
    commands = Source.commands!(files)

    quote do
      for file <- unquote(files), do: Module.put_attribute(__MODULE__, :external_resource, file)

      unquote_splicing(Enum.map(parts, &attribute(&1, commands)))

      @doc false
      def __mix_recompile__?, do: Enum.sort(Path.wildcard(unquote(@glob))) != unquote(files)
    end
  end

  # Sets the attribute `@command_<part>` of the caller.
  defp attribute(part, commands) do
    quote do
      Module.put_attribute(
        __MODULE__,
        unquote(attribute_name(part)),
        unquote(part(part, commands))
      )
    end
  end

  defp attribute_name(:names), do: :command_names
  defp attribute_name(:modules), do: :command_modules
  defp attribute_name(:exports), do: :command_exports
  defp attribute_name(:run_off_board), do: :command_run_off_board
  defp attribute_name(:moves_card), do: :command_moves_card
  defp attribute_name(:tools), do: :command_tools
  defp attribute_name(:inputs), do: :command_inputs

  defp part(:names, commands), do: Enum.map(commands, & &1.name)

  defp part(:modules, commands),
    do: Enum.map(commands, &{&1.name, {:__aliases__, [alias: false], &1.module}})

  defp part(:exports, commands), do: Enum.map(commands, &List.last(&1.module))

  defp part(:tools, commands),
    do: for(command <- commands, tool = command.opts[:tool], do: {command.name, tool})

  defp part(:inputs, commands),
    do: for(command <- commands, input = command.opts[:input], do: {command.name, input})

  defp part(:run_off_board, commands), do: declaring(commands, :run_off_board)
  defp part(:moves_card, commands), do: declaring(commands, :moves_card)

  # The name of each Command that declares `option: true`.
  defp declaring(commands, option),
    do: for(command <- commands, Keyword.get(command.opts, option, false), do: command.name)
end
