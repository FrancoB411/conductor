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
  - `input`: the params of a fix Command that are its input, as `[:param]` (conductor#574). ObanUniqueJob keys the fix
    by the hash of the Command's name and these params, so it runs once for each input. Each other param is context,
    such as the text of a notice: a change of it gives the same key. Each one must be a param of `params` or
    `optional`, or the compile fails and names it.
  - `run_off_board`: `true` when a removal of the Card from the Board does not cancel the Command's job.
  - `moves_card`: `true` when the Command moves a Card from one state to the next: its moves, its merge, the update of
    its branch, its code review, and each start, restart, end or message of its Engineer (conductor#492). A queued job
    of such a Command is the Card's Command in flight, "Conductor acts" (`StateKeeper.StopTable.acting/0`). A report of
    a Delay or of a change, a note to the TechLead and the other Commands move no Card (conductor#525).
  - `tool`: the MCP tool of a Command that a Role sends through the API (conductor#311), as `[args: [arg: "..."],
    optional: [arg: "..."]]`: each argument that it needs or may take, with its meaning, each one string literal, since
    `Conductor.CommandFiles` reads it from the source. Its text, what it does and when to call it, is the prompt
    `priv/prompts/tools/<name>.md`. `Conductor.Inputs.API.Tools` lists it to each Role that the Authorizer allows the
    Command.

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

    case Keyword.get(opts, :input, []) -- Keyword.keys(params ++ optional) do
      [] ->
        :ok

      unknown ->
        raise ArgumentError,
              "#{inspect(__CALLER__.module)} names #{inspect(unknown)} as input, which is no param of it"
    end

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
