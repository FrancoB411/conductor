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

  It fails the compile, and names the file, when a file holds no module, or its module declares no Command name; and
  it names the Command name that two modules declare. The caller compiles again when a file of the folder changes, comes
  or goes.
  """

  @glob Path.expand("commands/*.ex", __DIR__)

  defmacro __using__(parts) do
    files = @glob |> Path.wildcard() |> Enum.sort()
    commands = Enum.map(files, &read!/1)
    names = Enum.map(commands, & &1.name)

    case names -- Enum.uniq(names) do
      [] ->
        :ok

      [name | _] ->
        raise ArgumentError, "two Command modules declare the Command name #{inspect(name)}"
    end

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

  defp part(:names, commands), do: Enum.map(commands, & &1.name)

  defp part(:modules, commands),
    do: Enum.map(commands, &{&1.name, {:__aliases__, [alias: false], &1.module}})

  defp part(:exports, commands), do: Enum.map(commands, &List.last(&1.module))

  defp part(:run_off_board, commands),
    do:
      for(command <- commands, Keyword.get(command.opts, :run_off_board, false), do: command.name)

  # The name, the module (its alias parts) and the `use` options of the one Command module of `file`. The path is a file
  # of the fixed glob `@glob` under this source folder, read when a module compiles, never text of a request, so
  # Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  defp read!(file) do
    {_ast, found} =
      file
      |> File.read!()
      |> Code.string_to_quoted!(file: file)
      |> Macro.prewalk(%{}, &find/2)

    case found do
      %{module: _module, name: name} = command when is_atom(name) and not is_nil(name) ->
        command

      %{module: module} ->
        raise ArgumentError,
              "#{Enum.join(module, ".")} (#{Path.relative_to_cwd(file)}) declares no Command name: " <>
                "write `use Conductor.Command, name: :<name>`"

      _found ->
        raise ArgumentError, "#{Path.relative_to_cwd(file)} holds no Command module"
    end
  end

  defp find({:defmodule, _, [{:__aliases__, _, module} | _]} = ast, found),
    do: {ast, Map.put_new(found, :module, module)}

  defp find({:use, _, [{:__aliases__, _, [:Conductor, :Command]}, opts]} = ast, found)
       when is_list(opts),
       do: {ast, Map.merge(found, %{name: opts[:name], opts: opts})}

  defp find(ast, found), do: {ast, found}
end
