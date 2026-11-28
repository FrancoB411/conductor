defmodule Conductor.Check.NoDynamicCall do
  @moduledoc ~S"""
  Fails the build at each call in `lib/` whose module or function is built at run time (guides/architecture/boundary.md,
  rules 1, 5 and 6): `apply/2`, `apply/3`, `:erlang.apply`, `Module.concat`, `Module.safe_concat`, and an atom built
  from a string that starts `Elixir.` (`:"Elixir.#{name}"`). The `boundary` compiler sees only the calls it can read by
  name, so a dynamic call goes around it. The issue names the module, the call and its line.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      Call each function by its name. A module or function name built at run time goes around the `boundary`
      compiler (guides/architecture/boundary.md, rules 1, 5 and 6).
      """
    ]

  alias Conductor.Check.Calls

  @calls ~w(apply Kernel.apply :erlang.apply Module.concat Module.safe_concat)

  @impl true
  def run(%Credo.SourceFile{filename: "lib/" <> _} = source_file, params),
    do: Calls.issues(__MODULE__, source_file, params, &message/1)

  def run(_source_file, _params), do: []

  defp message(%{call: call, args: args} = found) do
    cond do
      call in @calls -> text(found, call)
      call == ":erlang.binary_to_atom" and module_string?(args) -> text(found, ~S(:"Elixir.#{...}"))
      true -> nil
    end
  end

  defp text(%{module: module}, call),
    do: "#{module || "A module"} builds a call at run time with #{call}; call the function by its name."

  defp module_string?([{:<<>>, _, ["Elixir." <> _ | _]} | _]), do: true
  defp module_string?(_args), do: false
end
