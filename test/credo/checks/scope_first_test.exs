defmodule Conductor.Check.ScopeFirstTest do
  @moduledoc "The check fails on a public function of a Command or Query that takes no Scope first (credo/checks/scope_first.ex)."

  use Credo.Test.Case

  alias Conductor.Check.ScopeFirst

  test "a Command function with no Scope first fails, with the module, the function and the line" do
    """
    defmodule Conductor.Commands.Wake do
      use Conductor.Command

      def run(card, line), do: {card, line}
    end
    """
    |> to_source_file("lib/conductor/commands/wake.ex")
    |> run_check(ScopeFirst)
    |> assert_issue(fn issue ->
      assert issue.line_no == 4
      assert issue.trigger == "run"
      assert issue.message =~ "Conductor.Commands.Wake.run/2"
    end)
  end

  test "a Query fails on no arguments, a guard, a default and a delegate" do
    """
    defmodule Conductor.Runtime.StateKeeper.Cards do
      use Conductor.Query

      def all, do: []
      def one(id) when is_integer(id), do: id
      def list(opts \\\\ []), do: opts
      defdelegate count(cards), to: Enum
      def stage(%Card{} = card), do: card
    end
    """
    |> to_source_file("lib/conductor/runtime/state_keeper/cards.ex")
    |> run_check(ScopeFirst)
    |> assert_issues(fn issues ->
      assert issues |> Enum.map(& &1.line_no) |> Enum.sort() == [4, 5, 6, 7, 8]
    end)
  end

  test "a Scope first, in each form, passes; a private function passes" do
    """
    defmodule Conductor.Commands.Wake do
      use Conductor.Command

      alias Conductor.Scope

      def run(%Scope{} = scope, card), do: {scope, card}
      def again(scope = %Scope{}, card), do: {scope, card}
      def owner(%Scope{role: :owner}, card) when is_integer(card), do: card
      def full(%Conductor.Scope{} = scope), do: scope
      def head(%Scope{} = scope, opts \\\\ [])
      def head(scope, opts), do: {scope, opts}
      defp helper(card), do: card
    end
    """
    |> to_source_file("lib/conductor/commands/wake.ex")
    |> run_check(ScopeFirst)
    |> assert_issue(fn issue ->
      # a later clause of a multi-clause function counts too: it must take the Scope first as well
      assert issue.line_no == 11
    end)
  end

  test "a module that is no Command and no Query passes" do
    """
    defmodule Conductor.Core.Card do
      def stage(card), do: card
    end

    defmodule Conductor.Commands.Wake do
      use Conductor.Command

      def run(%Conductor.Scope{} = scope), do: scope

      defmodule Inner do
        def plain(x), do: x
      end
    end
    """
    |> to_source_file("lib/conductor/core/card.ex")
    |> run_check(ScopeFirst)
    |> refute_issues()
  end
end
