defmodule Conductor.Check.NoDynamicCallTest do
  @moduledoc "The check fails on each call whose module or function is built at run time (credo/checks/no_dynamic_call.ex)."

  use Credo.Test.Case

  alias Conductor.Check.NoDynamicCall

  test "a Runtime module that calls apply/3 fails, with the module, the call and the line" do
    """
    defmodule Conductor.Runtime.Pick do
      def run(mod, fun), do: apply(mod, fun, [])
    end
    """
    |> to_source_file("lib/conductor/runtime/pick.ex")
    |> run_check(NoDynamicCall)
    |> assert_issue(fn issue ->
      assert issue.line_no == 2
      assert issue.trigger == "apply"
      assert issue.message =~ "Conductor.Runtime.Pick"
    end)
  end

  test "Module.concat, :erlang.apply, a capture of apply and an Elixir atom from a string fail" do
    """
    defmodule Conductor.Runtime.Build do
      def a(name), do: Module.concat(Conductor, name)
      def b(name), do: Module.safe_concat([Conductor, name])
      def c(m, f), do: :erlang.apply(m, f, [])
      def d(name), do: :"Elixir.Conductor.\#{name}"
      def e, do: &apply/2
    end
    """
    |> to_source_file("lib/conductor/runtime/build.ex")
    |> run_check(NoDynamicCall)
    |> assert_issues(fn issues ->
      assert Enum.map(issues, & &1.line_no) |> Enum.sort() == [2, 3, 4, 5, 6]
    end)
  end

  test "a call by its name, and a file outside lib/, pass" do
    """
    defmodule Conductor.Runtime.Pick do
      def run(x), do: Conductor.Core.pick(x)
      def atom(name), do: String.to_existing_atom("card_" <> name)
    end
    """
    |> to_source_file("lib/conductor/runtime/pick.ex")
    |> run_check(NoDynamicCall)
    |> refute_issues()

    "defmodule T do\n  def t, do: apply(Foo, :bar, [])\nend\n"
    |> to_source_file("test/t_test.exs")
    |> run_check(NoDynamicCall)
    |> refute_issues()
  end
end
