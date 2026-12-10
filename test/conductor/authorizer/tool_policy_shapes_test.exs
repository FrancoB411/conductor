defmodule Conductor.Authorizer.ToolPolicyShapesTest do
  # conductor#409: for each text rule of the ToolPolicy, one property for its forbidden commands in each shape of the
  # grammar of `Conductor.Authorizer.ShellLine`, and one for its near misses. Each shape that these properties found
  # has its own example test in tool_policy_test.exs.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Authorizer
  alias Conductor.Authorizer.ShellLine
  alias Conductor.Authorizer.ToolPolicy
  alias Conductor.Scope
  alias Conductor.Test.ShellShapes

  @tech_lead Scope.for_account("dendral-tech-lead", :tech_lead)
  @engineer Scope.for_engineer("conductor#409")

  # The answers for the TechLead and for an Engineer.
  defp answers(line) do
    call = ShellShapes.call(line)

    [
      Authorizer.authorize_command(@tech_lead, call, []),
      Authorizer.authorize_command(@engineer, call, [])
    ]
  end

  # The hook asks the ToolPolicy before each Bash call, so the reader of a line never crashes, whatever the line.
  property "ShellLine reads any line, also one with an open quote or bytes that are not UTF-8" do
    check all(
            line <-
              one_of([string(:printable), binary(), string([?# | ~c"'\"`$()|&;<> \\\n{}ab"])])
          ) do
      assert %{commands: commands, hidden: hidden} = ShellLine.read(line)
      assert is_list(commands) and is_list(hidden)
    end
  end

  for rule <- ShellShapes.text_rules() do
    @rule rule

    property "#{rule}: its forbidden command is refused in each shape, with the rule's use line" do
      use = ToolPolicy.rule(@rule).use

      check all({rule, line} <- ShellShapes.forbidden_in_shape(@rule), max_runs: 200) do
        for answer <- answers(line), do: assert({:refused, ^rule, ^use} = answer, inspect(line))
      end
    end

    property "#{rule}: its near misses pass in each shape" do
      check all(line <- ShellShapes.allowed_in_shape(@rule), max_runs: 200) do
        assert answers(line) == [:ok, :ok], inspect(line)
      end
    end
  end
end
