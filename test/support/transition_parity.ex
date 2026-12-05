defmodule Conductor.TransitionParity do
  @moduledoc """
  The Transition check of rule and term parity (guides/architecture/ui-and-operations.md, section 5; conductor#209):
  each Check that a Transition names is a module of `lib/conductor/core/lifecycle/checks/`. A Transition is a module
  of lib/ with the behaviour `Conductor.Core.Lifecycle.Transition`; its `checks/0` lists its Checks. A name with no module
  compiles, because an alias is only an atom, so only this check finds it.

  `test/architecture/transition_parity_test.exs` runs it on this clone.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.FingerprintLists],
    exports: []

  alias Conductor.Core.Lifecycle.Transition
  alias Conductor.FingerprintLists

  @doc "Every Transition module of the app: each module of lib/ that names the Transition behaviour."
  @spec transitions() :: [module()]
  def transitions do
    {:ok, modules} = :application.get_key(:conductor, :modules)
    for module <- modules, Transition in behaviours(module), do: module
  end

  defp behaviours(module),
    do: module.module_info(:attributes) |> Keyword.get_values(:behaviour) |> List.flatten()

  @doc """
  `:ok`, or `{:error, message}` when a module of `transitions` names a Check that is not a Check module of the app.
  The message names each such Transition and Check.
  """
  @spec check([module()]) :: :ok | {:error, String.t()}
  def check(transitions \\ transitions()) do
    checks = MapSet.new(FingerprintLists.checks())

    missing =
      for transition <- transitions, check <- transition.checks(), check not in checks do
        "#{inspect(transition)} names #{inspect(check)}"
      end

    case missing do
      [] ->
        :ok

      missing ->
        {:error,
         "Each Check that a Transition names is a module of lib/conductor/core/lifecycle/checks/ " <>
           "(guides/architecture/ui-and-operations.md, section 5). Write the Check, or take it out of the " <>
           "Transition:\n" <> Enum.join(missing, "\n")}
    end
  end
end
