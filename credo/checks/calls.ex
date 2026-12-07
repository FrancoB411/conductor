defmodule Conductor.Check.Calls do
  @moduledoc """
  The one walk through a syntax tree for the custom Credo checks of Conductor (`credo/checks/`).

  `calls/1` gives each function call in a source as `%{module, function, call, args, line}`:

  - `module` is the name of the module that holds the call (`"Conductor.Core.Card"`), or nil outside a module;
  - `function` is the name and arity of the function that holds the call (`"wait/3"`), or nil outside a function;
  - `call` is `"Module.function"` for a remote call, with its alias resolved (`alias Foo.Bar` makes `Bar.x` into
    `"Foo.Bar.x"`), or `"function"` for a local call; an Erlang module keeps its colon (`":erlang.apply"`);
  - `args` is the list of argument nodes; a capture (`&Mod.fun/2`) gives `:capture`;
  - `target` is the module name of the first argument when it names a module, with its alias resolved
    (`GenServer.call(Bar, :get)` after `alias Foo.Bar` gives `"Foo.Bar"`), or nil;
  - a struct (`%Mod{...}`) counts as the call `"%Mod"`, with its alias resolved, and its fields as its one argument;
  - `line` is the line of the call.

  A call through a variable (`mod.fun()`) has no name, so it shows nowhere: `Conductor.Check.NoDynamicCall` fails the
  build on the ways to build that variable.
  """

  @defs [:def, :defp, :defmacro, :defmacrop]

  @doc "Each call in `ast`, in order of line."
  def calls(ast) do
    {_ast, {_stack, _aliases, found, _functions}} = Macro.traverse(ast, {[], %{}, [], []}, &pre/2, &post/2)
    Enum.sort_by(found, & &1.line)
  end

  @doc """
  Each call of `source`, the text of the file `path`, that `keep?` keeps, as `"<path>:<line>: <module> calls <call>"`.
  The architecture tests (`test/architecture/`) name each break of a rule with it.
  """
  def breaks(path, source, keep?) do
    for found <- calls(Code.string_to_quoted!(source)),
        keep?.(found),
        do: "#{path}:#{found.line}: #{found.module || "a module"} calls #{found.call}"
  end

  @doc """
  The issues of `check` in `source_file` (a `Credo.SourceFile`): `message` takes each call of `calls/1` and gives the
  issue's message, or nil for a call that keeps the rule.
  """
  def issues(check, source_file, params, message) do
    issue_meta = Credo.IssueMeta.for(source_file, params)

    for found <- calls(Credo.Code.ast(source_file)), text = message.(found), text != nil do
      check.format_issue(issue_meta, message: text, trigger: found.call, line_no: found.line)
    end
  end

  defp pre(node, {stack, aliases, found, functions}) do
    functions = if function = function(node), do: [function | functions], else: functions
    {node, {stack, aliases, found}} = pre_call(node, {stack, aliases, found}, List.first(functions))
    {node, {stack, aliases, found, functions}}
  end

  defp post(node, {stack, aliases, found, functions}) do
    functions = if function(node), do: tl(functions), else: functions
    stack = if match?({:defmodule, _, [{:__aliases__, _, _} | _]}, node), do: tl(stack), else: stack
    {node, {stack, aliases, found, functions}}
  end

  # The name and arity of the function that `node` defines, or nil when it defines none.
  defp function({kind, _, [{:when, _, [head | _]} | _]}) when kind in @defs, do: name_arity(head)
  defp function({kind, _, [head | _]}) when kind in @defs, do: name_arity(head)
  defp function(_node), do: nil

  defp name_arity({name, _, args}) when is_atom(name), do: "#{name}/#{length(List.wrap(args))}"
  defp name_arity(_head), do: nil

  defp pre_call({:defmodule, _, [{:__aliases__, _, parts} | _]} = node, {stack, aliases, found}, _function) do
    name = Enum.map_join(parts, ".", &to_string/1)
    full = if stack == [], do: name, else: hd(stack) <> "." <> name
    {node, {[full | stack], aliases, found}}
  end

  defp pre_call({:alias, _, [{:__aliases__, _, parts}, [as: {:__aliases__, _, [as]}]]} = node, {stack, aliases, found}, _f),
    do: {node, {stack, Map.put(aliases, as, parts), found}}

  defp pre_call({:alias, _, [{:__aliases__, _, parts}]} = node, {stack, aliases, found}, _function),
    do: {node, {stack, Map.put(aliases, List.last(parts), parts), found}}

  # a capture: `&Mod.fun/2` or `&fun/2`; the walk goes no further into it, so the call counts once
  defp pre_call({:&, meta, [{:/, _, [target, arity]}]} = node, {stack, aliases, found}, function)
       when is_integer(arity) do
    case capture_name(target, aliases) do
      nil -> {node, {stack, aliases, found}}
      name -> {{:&, meta, []}, {stack, aliases, [entry(stack, function, name, :capture, meta, aliases) | found]}}
    end
  end

  # a struct: `%Mod{...}` gives the call `"%Mod"`, with its alias resolved, and its fields as the one argument
  defp pre_call({:%, meta, [{:__aliases__, _, _} = mod, fields]} = node, {stack, aliases, found}, function) do
    case module_name(mod, aliases) do
      nil -> {node, {stack, aliases, found}}
      name -> {node, {stack, aliases, [entry(stack, function, "%" <> name, [fields], meta, aliases) | found]}}
    end
  end

  defp pre_call({{:., _, [mod, fun]}, meta, args} = node, {stack, aliases, found}, function)
       when is_atom(fun) and is_list(args) do
    case module_name(mod, aliases) do
      nil -> {node, {stack, aliases, found}}
      name -> {node, {stack, aliases, [entry(stack, function, "#{name}.#{fun}", args, meta, aliases) | found]}}
    end
  end

  defp pre_call({fun, meta, args} = node, {stack, aliases, found}, function)
       when is_atom(fun) and is_list(args) and fun not in [:__aliases__, :__block__, :., :&] do
    {node, {stack, aliases, [entry(stack, function, Atom.to_string(fun), args, meta, aliases) | found]}}
  end

  defp pre_call(node, acc, _function), do: {node, acc}

  defp entry(stack, function, call, args, meta, aliases) do
    %{
      module: List.first(stack),
      function: function,
      call: call,
      args: args,
      target: target(args, aliases),
      line: meta[:line]
    }
  end

  defp target([{:__aliases__, _, _} = mod | _], aliases), do: module_name(mod, aliases)
  defp target(_args, _aliases), do: nil

  defp capture_name({{:., _, [mod, fun]}, _, _}, aliases) when is_atom(fun) do
    case module_name(mod, aliases) do
      nil -> nil
      name -> "#{name}.#{fun}"
    end
  end

  defp capture_name({fun, _, context}, _aliases) when is_atom(fun) and is_atom(context), do: Atom.to_string(fun)
  defp capture_name(_target, _aliases), do: nil

  defp module_name({:__aliases__, _, [first | rest] = parts}, aliases) when is_atom(first) do
    full = if Map.has_key?(aliases, first), do: aliases[first] ++ rest, else: parts
    if Enum.all?(full, &is_atom/1), do: Enum.map_join(full, ".", &to_string/1)
  end

  defp module_name(erlang, _aliases) when is_atom(erlang), do: inspect(erlang)
  defp module_name(_other, _aliases), do: nil
end
