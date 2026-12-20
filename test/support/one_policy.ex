defmodule Conductor.OnePolicy do
  @moduledoc """
  The two checks of the one policy (guides/architecture/ui-and-operations.md, section 5; conductor#532). The policy
  `Conductor.Authorizer.Policy` denies by default, so an action that it does not name is refused to every role, also
  the Owner. And a permission outside the Authorizer is a second policy that nobody reads.

  - `actions_check/3`: each Command name, and each literal action of an `Authorizer.authorize` call in lib/, is an
    action of the policy.
  - `permissions_check/1`: no module outside the Authorizer uses LetMe or builds `{:error, :unauthorized}` as a
    value. A pattern, a function head and a type may name it: they read the Authorizer's answer.

  Both read the source as data, by the walk of the Credo checks (`Conductor.Check.Calls`, which test/test_helper.exs
  loads), as `Conductor.MarkerPosts` does. `test/conductor/authorizer/policy_test.exs` runs them on this clone.
  """

  # The walk of credo/checks/ is not part of the app: test/test_helper.exs loads it before the first test.
  @compile {:no_warn_undefined, Conductor.Check.Calls}

  alias Conductor.Check.Calls

  @policy_file "lib/conductor/authorizer/policy.ex"

  # The type attributes: they name the answer, and build no value.
  @types [:spec, :type, :typep, :opaque, :callback, :macrocallback]

  @doc """
  `:ok`, or `{:error, message}` when a name of `commands` is no action of `actions`. The same is true for a literal
  action of an `Authorizer.authorize` call in `sources`, a list of `{path, text}`. `actions` are the actions of the
  policy, from `Policy.list_rules/0`. The test gives them, because a module of lib/ may not read the policy. The
  message names each Command, or the file and the line of each call, and the policy file.
  """
  @spec actions_check([atom()], [{Path.t(), String.t()}], [atom()]) :: :ok | {:error, String.t()}
  def actions_check(commands, sources, actions) do
    missing_commands =
      for name <- commands, name not in actions, do: "the Command #{inspect(name)}"

    missing_calls =
      for {path, text} <- sources,
          found <- Calls.calls(Code.string_to_quoted!(text)),
          found.call == "Conductor.Authorizer.authorize",
          action = literal_action(found.args),
          action not in actions,
          do: "#{path}:#{found.line}: #{found.module || "a module"} asks for #{inspect(action)}"

    case missing_commands ++ missing_calls do
      [] ->
        :ok

      missing ->
        {:error,
         "The Authorizer refuses an action that its policy does not name, to every role. Add an action of each to " <>
           "#{@policy_file}:\n" <> Enum.join(missing, "\n")}
    end
  end

  defp literal_action([_scope, action | _rest]) when is_atom(action), do: action
  defp literal_action(_args), do: nil

  @doc """
  `:ok`, or `{:error, message}` when a module of `sources`, a list of `{path, text}`, outside the Authorizer uses
  LetMe or builds `{:error, :unauthorized}` as a value. The message names the file, the line and the module of each.
  """
  @spec permissions_check([{Path.t(), String.t()}]) :: :ok | {:error, String.t()}
  def permissions_check(sources) do
    breaks =
      for {path, text} <- sources,
          not authorizer?(path),
          found <- breaks(text),
          do: "#{path}:#{found}"

    case breaks do
      [] ->
        :ok

      breaks ->
        {:error,
         "Only the Authorizer defines a permission (guides/architecture/security-and-policy.md, section 2). Ask " <>
           "Conductor.Authorizer.authorize/3, and add the rule to #{@policy_file}:\n" <>
           Enum.join(breaks, "\n")}
    end
  end

  @doc "Each source file of lib/, as `{path, text}`."
  def lib_sources,
    do: for(path <- Enum.sort(Path.wildcard("lib/**/*.ex")), do: {path, File.read!(path)})

  defp authorizer?(path),
    do:
      path == "lib/conductor/authorizer.ex" or
        String.starts_with?(path, "lib/conductor/authorizer/")

  # Each break of `text`, as "<line>: <module> <what>". The literal encoder gives each tuple and atom its line.
  defp breaks(text) do
    ast = Code.string_to_quoted!(text, literal_encoder: &{:ok, {:__block__, &2, [&1]}})

    lets =
      for found <- Calls.calls(ast), let_me?(found), do: {found.line, found.module, "uses LetMe"}

    refusals =
      ast
      |> refusals(:value, nil)
      |> Enum.map(fn {line, module} -> {line, module, "builds {:error, :unauthorized}"} end)

    for {line, module, what} <- Enum.sort(lets ++ refusals),
        do: "#{line}: #{module || "a module"} #{what}"
  end

  defp let_me?(%{call: "use", args: [{:__aliases__, _, [:LetMe | _]} | _]}), do: true
  defp let_me?(_found), do: false

  # Each `{line, module}` where `ast` builds `{:error, :unauthorized}` as a value. `mode` is :value or :pattern.
  defp refusals({:__block__, meta, [{left, right}]}, mode, module) do
    if mode == :value and literal(left) == :error and literal(right) == :unauthorized,
      do: [{meta[:line], module}],
      else: refusals(left, mode, module) ++ refusals(right, mode, module)
  end

  defp refusals({:defmodule, _, [name, body]}, mode, module),
    do: refusals(body, mode, module_name(name, module))

  defp refusals({:@, _, [{attribute, _, _}]}, _mode, _module) when attribute in @types, do: []

  defp refusals({kind, _, [head, body]}, _mode, module)
       when kind in [:def, :defp, :defmacro, :defmacrop],
       do: refusals(head, :pattern, module) ++ refusals(body, :value, module)

  # The left side of a clause, a `with` step or a match is a pattern.
  defp refusals({op, _, [left, right]}, mode, module) when op in [:->, :<-, :=],
    do: refusals(left, :pattern, module) ++ refusals(right, mode, module)

  defp refusals({left, _, right}, mode, module),
    do: refusals(left, mode, module) ++ refusals(right, mode, module)

  defp refusals(list, mode, module) when is_list(list),
    do: Enum.flat_map(list, &refusals(&1, mode, module))

  defp refusals({left, right}, mode, module),
    do: refusals(left, mode, module) ++ refusals(right, mode, module)

  defp refusals(_leaf, _mode, _module), do: []

  defp literal({:__block__, _, [value]}), do: value
  defp literal(value), do: value

  defp module_name({:__aliases__, _, parts}, outer) do
    name = Enum.map_join(parts, ".", &to_string/1)
    if outer, do: outer <> "." <> name, else: name
  end

  defp module_name(_name, outer), do: outer
end
