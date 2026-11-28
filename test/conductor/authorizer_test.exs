defmodule Conductor.AuthorizerTest do
  @moduledoc "The Authorizer allows only what its LetMe policy allows, and denies by default (lib/conductor/authorizer.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Authorizer
  alias Conductor.Scope

  @owner Scope.for_account("dendral-owner", :owner)
  @tech_lead Scope.for_account("dendral-tech-lead", :tech_lead)
  @engineer Scope.for_account("engineer-1", :engineer)
  @not_scopes [%{role: :owner}, :owner]

  test "an action the policy does not name is refused for every Scope" do
    for scope <- [@owner, @tech_lead, @engineer, Scope.system()] do
      assert Authorizer.authorize(scope, :not_an_action) == {:error, :unauthorized}
      assert Authorizer.authorize(scope, :not_an_action, %{card: 1}) == {:error, :unauthorized}
    end
  end

  test "the Owner may do :noop" do
    assert Authorizer.authorize(@owner, :noop) == :ok
    assert Authorizer.authorize(@owner, :noop, %{card: 1}) == :ok
  end

  test "every Role but the Owner is refused :noop" do
    for scope <- [@tech_lead, @engineer, Scope.system()] do
      assert Authorizer.authorize(scope, :noop) == {:error, :unauthorized}
    end
  end

  test "a caller with no Scope cannot ask" do
    # The caller comes from a list, so the type checker does not refuse the call before it runs.
    for caller <- @not_scopes do
      assert_raise FunctionClauseError, fn -> Authorizer.authorize(caller, :noop) end
    end
  end
end
