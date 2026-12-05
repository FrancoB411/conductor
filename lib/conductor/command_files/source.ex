defmodule Conductor.CommandFiles.Source do
  @moduledoc """
  Reads the source of each Command file as data, for `Conductor.CommandFiles` when a module compiles (conductor#249). It
  loads no module, so its reader takes no module dependency on the Commands.
  """

  @typedoc "One Command module: its name, its module (the alias parts) and its `use Conductor.Command` options."
  @type command :: %{name: atom(), module: [atom()], opts: keyword()}

  @doc """
  The Command of each file of `files`, in their order. It raises, and names the file, when a file holds no module, or
  its module declares no Command name; and it names the Command name that two modules declare.
  """
  @spec commands!([Path.t()]) :: [command()]
  def commands!(files) do
    commands = Enum.map(files, &read!/1)
    names = Enum.map(commands, & &1.name)

    case names -- Enum.uniq(names) do
      [] ->
        commands

      [name | _] ->
        raise ArgumentError, "two Command modules declare the Command name #{inspect(name)}"
    end
  end

  # The one Command module of `file`. The path is a file of the fixed glob of `Conductor.CommandFiles` under the source
  # folder, read when a module compiles, never text of a request, so Sobelow's traversal finding does not apply.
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
