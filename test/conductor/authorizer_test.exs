defmodule Conductor.AuthorizerTest do
  @moduledoc "The Authorizer allows only what its LetMe policy allows, and denies by default (lib/conductor/authorizer.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Authorizer
  alias Conductor.Scope

  @owner %Scope{account: "dendral-owner", role: :owner}
  @tech_lead %Scope{account: "dendral-tech-lead", role: :tech_lead}
  @engineer %Scope{account: "engineer-1", role: :engineer}
  @not_scopes [%{role: :owner}, :owner]

  test "an action the policy does not name is refused for every Scope" do
    for scope <- [@owner, @tech_lead, @engineer, Scope.system()] do
      assert Authorizer.authorize(scope, :not_an_action) == {:error, :unauthorized}
      assert Authorizer.authorize(scope, :not_an_action, %{card: 1}) == {:error, :unauthorized}
    end
  end

  test "the Owner and the system Scope may merge a pull request" do
    for scope <- [@owner, Scope.system()] do
      assert Authorizer.authorize(scope, :merge_pull_request) == :ok
      assert Authorizer.authorize(scope, :merge_pull_request, "conductor#1") == :ok
    end
  end

  test "the TechLead and an Engineer are refused the merge" do
    for scope <- [@tech_lead, @engineer] do
      assert Authorizer.authorize(scope, :merge_pull_request) == {:error, :unauthorized}
    end
  end

  test ":noop is gone from the policy" do
    assert Authorizer.authorize(@owner, :noop) == {:error, :unauthorized}
  end

  test "a caller with no Scope cannot ask" do
    # The caller comes from a list, so the type checker does not refuse the call before it runs.
    for caller <- @not_scopes do
      assert_raise FunctionClauseError, fn ->
        Authorizer.authorize(caller, :merge_pull_request)
      end
    end
  end
end
