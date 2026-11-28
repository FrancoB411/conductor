defmodule Conductor.Query do
  @moduledoc """
  `use Conductor.Query` marks a module as a Query. It adds nothing else: the Credo check
  `Conductor.Check.ScopeFirst` finds the mark, and fails the build on each public function of the module that does
  not take a `%Conductor.Scope{}` as its first argument (guides/architecture/boundary.md, rule 2).
  """

  defmacro __using__(_opts), do: nil
end
