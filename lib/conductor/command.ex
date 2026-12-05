defmodule Conductor.Command do
  @moduledoc """
  `use Conductor.Command, name: :<name>` marks a module of `lib/conductor/commands/` as the Command of that name
  (conductor#249). The Credo check `Conductor.Check.ScopeFirst` finds the mark, and fails the build on each public
  function of the module that does not take a `%Conductor.Scope{}` as its first argument
  (guides/architecture/boundary.md, rule 2). `Conductor.CommandFiles` reads the name from the source, so a new Command
  edits no shared list.

  The options:

  - `name` (required): the Command name, as the CommandPicker picks it and as its job names it. A module with no name
    fails the compile, and the error names the module.
  - `params`: the params of the module's `run/2`, as `[param: "job arg"]`: ObanUniqueJob keeps each Command as a job
    whose args are JSON text, and runs the module with the value of each job arg under its param. The default is
    `[card: "card"]`.
  - `optional`: more params in the same form, which a job may lack. A job that has them all gives them all; a job that
    lacks one gives only `params`. A job that lacks a param of `params` gives only `card`.
  - `run_off_board`: `true` when a removal of the Card from the Board does not cancel the Command's job.

  The mark makes `__params__/1`, which turns a job's args into the params of `run/2`.
  """

  defmacro __using__(opts) do
    name = opts[:name]

    if not is_atom(name) or is_nil(name),
      do:
        raise(
          ArgumentError,
          "#{inspect(__CALLER__.module)} declares no Command name: write `use Conductor.Command, name: :<name>`"
        )

    params = Keyword.get(opts, :params, card: "card")
    optional = Keyword.get(opts, :optional, [])

    # The last clause gives the Card alone, as ObanUniqueJob did for a job of an older form before conductor#249.
    clauses = Enum.uniq([params ++ optional, params, [card: "card"]])

    quote do
      @doc false
      def __params__(args)

      unquote_splicing(Enum.map(clauses, &params_clause/1))
    end
  end

  # One clause of `__params__/1`: it matches each job arg of `pairs`, and gives each under its param.
  defp params_clause(pairs) do
    args = {:%{}, [], for({param, arg} <- pairs, do: {arg, Macro.var(param, __MODULE__)})}
    params = {:%{}, [], for({param, _arg} <- pairs, do: {param, Macro.var(param, __MODULE__)})}

    quote do
      def __params__(unquote(args)), do: unquote(params)
    end
  end
end
