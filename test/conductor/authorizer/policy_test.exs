defmodule Conductor.Authorizer.PolicyTest do
  # conductor#506: a push to master stays refused, also when the Engineer names its own branch as the source of the
  # refspec. Its settings allow the push of `engineer/<n>-*`, which matches `engineer/<n>-x:master` too, so the deny
  # rule `push_master` of the policy (lib/conductor/authorizer/policy.ex) must refuse it. The laws of the tool policy
  # (test/conductor/authorizer/tool_policy_shapes_test.exs) keep each other shape of the push.
  use ExUnit.Case, async: true

  alias Conductor.Authorizer
  alias Conductor.Scope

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
end
