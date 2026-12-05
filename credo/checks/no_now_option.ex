defmodule Conductor.Check.NoNowOption do
  @moduledoc """
  Fails the build at each `:now` option in `lib/`: a call that passes the time as `now: ...` in its keyword list, and a
  read of the option with `Keyword` or `opts[:now]` (guides/architecture/boundary.md, rule 8). A function that takes the
  time as an option lets its caller pick the time, so two modules can disagree on it. Every module gets the time from
  the Clock: the StateKeeper's `Clock` Fact. A struct or a map with a `now` field is no option, and passes. The issue
  names the module, the call and its line.
  """

  use Credo.Check,
    base_priority: :high,
    category: :warning,
    explanations: [
      check: """
      No function of Conductor takes the time as a `:now` option. Every module gets the time from the Clock
      (guides/architecture/boundary.md, rule 8).
      """
    ]

  alias Conductor.Check.Calls

  @reads ~w(Keyword.get Keyword.fetch Keyword.fetch! Keyword.get_lazy Keyword.pop Keyword.pop! Keyword.has_key?
            Keyword.take Keyword.validate Keyword.validate! Access.get)

  @impl true
  def run(%Credo.SourceFile{filename: "lib/" <> _} = source_file, params),
    do: Calls.issues(__MODULE__, source_file, params, &message/1)

  def run(_source_file, _params), do: []

  # A struct's fields are no option: `%Clock{now: t}` and `defstruct now: nil`.
  defp message(%{call: "%" <> _}), do: nil
  defp message(%{call: "defstruct"}), do: nil
  # A map update is no option either: `%{state | now: t}`.
  defp message(%{call: "|"}), do: nil

  defp message(%{module: module, call: call, args: args}) when is_list(args) do
    if passes_now?(args) or (call in @reads and Enum.any?(args, &names_now?/1)),
      do: "#{module || "A module"} uses a :now option in #{call}; get the time from the Clock."
  end

  defp message(_found), do: nil

  # A keyword list argument with the key :now: `f(x, now: t)`.
  defp passes_now?(args), do: Enum.any?(args, &(is_list(&1) and Keyword.keyword?(&1) and Keyword.has_key?(&1, :now)))

  defp names_now?(:now), do: true
  defp names_now?(list) when is_list(list), do: :now in list
  defp names_now?(_arg), do: false
end
