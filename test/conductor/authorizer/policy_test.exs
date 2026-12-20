defmodule Conductor.Authorizer.PolicyTest do
  # conductor#506: a push to master stays refused, also when the Engineer names its own branch as the source of the
  # refspec. Its settings allow the push of `engineer/<n>-*`, which matches `engineer/<n>-x:master` too, so the deny
  # rule `push_master` of the policy (lib/conductor/authorizer/policy.ex) must refuse it. The laws of the tool policy
  # (test/conductor/authorizer/tool_policy_shapes_test.exs) keep each other shape of the push.
  # conductor#532: the policy names each action that the code asks for, and only the Authorizer defines a permission
  # (guides/architecture/ui-and-operations.md, section 5). `Conductor.OnePolicy` reads lib/ of this clone.
  use ExUnit.Case, async: true

  alias Conductor.Authorizer
  alias Conductor.Authorizer.Policy
  alias Conductor.Core.CommandNames
  alias Conductor.OnePolicy
  alias Conductor.Scope

  defp actions, do: Enum.map(Policy.list_rules(), & &1.action)

  @engineer Scope.for_engineer("conductor#495")

  defp bash(command),
    do: %{tool: "Bash", input: %{"command" => command}, card: nil, labels: [], label_ids: %{}}

  test "the policy refuses the push of the Engineer's own branch to master" do
    for command <- [
          "git push origin engineer/495-x:master",
          "git push -u origin engineer/495-x:master",
          "git push origin engineer/495-x:refs/heads/master",
          "git push origin +engineer/495-x:master",
          "git push --force origin engineer/495-x:master",
          "git push origin HEAD:master"
        ] do
      assert {:refused, :push_master, _use} =
               Authorizer.authorize_command(@engineer, bash(command), []),
             command
    end
  end

  test "the policy refuses no push of the Engineer's own branch to the same branch" do
    for command <- [
          "git push origin engineer/495-x",
          "git push -u origin engineer/495-update-only-a-branch-truly-behind"
        ] do
      assert Authorizer.authorize_command(@engineer, bash(command), []) == :ok, command
    end
  end

  test "each action that the code asks the Authorizer, and each Command, is an action of the policy" do
    assert OnePolicy.actions_check(CommandNames.all(), OnePolicy.lib_sources(), actions()) == :ok
  end

  test "only the Authorizer defines a permission" do
    assert OnePolicy.permissions_check(OnePolicy.lib_sources()) == :ok
  end

  test "a literal action that the policy does not name fails, and a pattern of the refusal passes" do
    source = """
    defmodule Conductor.Inputs.API.PaintRoute do
      alias Conductor.Authorizer

      @spec call(map()) :: :ok | {:error, :unauthorized}
      def call(scope) do
        case Authorizer.authorize(scope, :paint_card) do
          {:error, :unauthorized} = refused -> refused
          :ok -> :ok
        end
      end

      def again({:error, :unauthorized}), do: :refused
    end
    """

    assert {:error, message} =
             OnePolicy.actions_check([], [{"lib/paint_route.ex", source}], actions())

    assert message =~ "lib/paint_route.ex:6: Conductor.Inputs.API.PaintRoute asks for :paint_card"
    assert OnePolicy.permissions_check([{"lib/paint_route.ex", source}]) == :ok
  end

  test "a module outside the Authorizer that uses LetMe fails" do
    source = "defmodule Conductor.Inputs.API.Rules do\n  use LetMe.Policy\nend\n"

    assert {:error, message} = OnePolicy.permissions_check([{"lib/rules.ex", source}])
    assert message =~ "lib/rules.ex:2: Conductor.Inputs.API.Rules uses LetMe"
    assert OnePolicy.permissions_check([{"lib/conductor/authorizer/rules.ex", source}]) == :ok
  end
end
