defmodule Conductor.Authorizer.RuleNamesTest do
  # The Authorizer keys each rule of the policy by its action, so a second rule with the same action fails the compile
  # (conductor#126).
  use ExUnit.Case, async: true

  alias Conductor.Authorizer.RuleNames

  test "each action of the policy maps to its rule name" do
    rules = [
      %{action: :grant, name: :conductor_grant},
      %{action: :read_card, name: :conductor_read_card}
    ]

    assert RuleNames.by_action(rules) == %{
             grant: :conductor_grant,
             read_card: :conductor_read_card
           }

    assert RuleNames.by_action([]) == %{}
  end

  test "a second rule with the same action fails the compile, and names the action and both rules" do
    rules = [%{action: :grant, name: :conductor_grant}, %{action: :grant, name: :card_grant}]

    error = assert_raise CompileError, fn -> RuleNames.by_action(rules) end
    assert Exception.message(error) =~ ":grant"
    assert Exception.message(error) =~ ":conductor_grant"
    assert Exception.message(error) =~ ":card_grant"
  end

  test "a module whose policy names one action twice does not compile" do
    source = """
    defmodule Conductor.Authorizer.RuleNamesTest.TwoObjects do
      use LetMe.Policy

      object :conductor do
        action :grant do
          allow true
        end
      end

      object :card do
        action :grant do
          allow true
        end
      end
    end

    defmodule Conductor.Authorizer.RuleNamesTest.Keys do
      @rules Conductor.Authorizer.RuleNames.by_action(Conductor.Authorizer.RuleNamesTest.TwoObjects.list_rules())
      def rules, do: @rules
    end
    """

    assert_raise CompileError, ~r/two rules/, fn ->
      ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_string(source) end)
    end
  end
end
