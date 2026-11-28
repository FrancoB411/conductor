defmodule Conductor.Check.ScopeFirst do
  @moduledoc """
  Fails the build at each public function of a Command or a Query whose first argument is not a `%Scope{}` pattern
  (guides/architecture/boundary.md, rule 2). A module is a Command when it holds `use Conductor.Command`, and a Query
  when it holds `use Conductor.Query`. A first argument passes when it is `%Scope{...}` or `%Conductor.Scope{...}`,
  alone or matched to a variable (`%Scope{} = scope`, `scope = %Scope{}`), with or without a default. Each clause of
  `def` counts, and each `defdelegate`, since both make a public function. The issue names the module, the function
  and its line.

  It fails the build from the start, not as a warning first: no Command or Query existed when it came
  (`dendral/conductor#12`), so nothing needed migration.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      Every Command and Query takes the Scope of who acts as its first argument and asks the Authorizer with it
      (guides/architecture/boundary.md, rule 2). Write the first argument as `%Scope{} = scope`.
      """
    ]

  alias Conductor.Check.Calls

  @markers [[:Conductor, :Command], [:Conductor, :Query]]
  @scopes [[:Scope], [:Conductor, :Scope]]

  @impl true
  def run(%Credo.SourceFile{} = source_file, params) do
    issue_meta = Credo.IssueMeta.for(source_file, params)
    calls = Calls.calls(Credo.Code.ast(source_file))
    marked = for %{call: "use", args: [{:__aliases__, _, parts} | _], module: module} <- calls, parts in @markers, do: module

    for %{call: call, args: [head | _], module: module} <- calls,
        call in ["def", "defdelegate"],
        module in marked,
        {name, args, line} <- [function_head(head)],
        not scope_first?(args) do
      function = "#{name}/#{length(args)}"

      format_issue(issue_meta,
        message: "#{module}.#{function} takes no %Conductor.Scope{} as its first argument; a Command or Query takes it first.",
        trigger: Atom.to_string(name),
        line_no: line
      )
    end
  end

  # The name, the argument list and the line of a function head; `def f when ...` keeps its guard out.
  defp function_head({:when, _, [head | _]}), do: function_head(head)
  defp function_head({name, meta, args}) when is_atom(name) and is_list(args), do: {name, args, meta[:line]}
  defp function_head({name, meta, context}) when is_atom(name) and is_atom(context), do: {name, [], meta[:line]}
  # a name built by a macro (`def unquote(name)(...)`) has no name to check
  defp function_head(_head), do: nil

  defp scope_first?([first | _]), do: scope?(first)
  defp scope_first?([]), do: false

  defp scope?({:%, _, [{:__aliases__, _, parts}, _fields]}), do: parts in @scopes
  defp scope?({:=, _, [left, right]}), do: scope?(left) or scope?(right)
  defp scope?({:\\, _, [arg, _default]}), do: scope?(arg)
  defp scope?(_arg), do: false
end
