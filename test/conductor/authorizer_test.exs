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

  test "every proven Role may ask who it is; the system Scope may not" do
    for scope <- [@owner, @tech_lead, Scope.for_engineer("conductor#1")] do
      assert Authorizer.authorize(scope, :who_am_i) == :ok
    end

    assert Authorizer.authorize(Scope.system(), :who_am_i) == {:error, :unauthorized}
  end

  test "an Engineer reads only its own Card; the Owner and the TechLead read any Card" do
    engineer = Scope.for_engineer("conductor#1")
    assert Authorizer.authorize(engineer, :read_card, "conductor#1") == :ok
    assert Authorizer.authorize(engineer, :read_card, "conductor#2") == {:error, :unauthorized}
    assert Authorizer.authorize(engineer, :read_card, nil) == {:error, :unauthorized}
    # An Engineer Scope with no Card reads no Card.
    assert Authorizer.authorize(@engineer, :read_card, nil) == {:error, :unauthorized}

    for scope <- [@owner, @tech_lead] do
      assert Authorizer.authorize(scope, :read_card, "conductor#2") == :ok
    end
  end

  # conductor#59: the query of the Action log of a Card.
  test "the Owner and the TechLead read the Action log of any Card; an Engineer and the system Scope may not" do
    for scope <- [@owner, @tech_lead] do
      assert Authorizer.authorize(scope, :read_action_log, "conductor#2") == :ok
    end

    for scope <- [Scope.for_engineer("conductor#2"), Scope.system()] do
      assert Authorizer.authorize(scope, :read_action_log, "conductor#2") ==
               {:error, :unauthorized}
    end
  end

  test "only the Owner reads the TechLead token" do
    assert Authorizer.authorize(@owner, :read_tech_lead_token) == :ok

    for scope <- [@tech_lead, Scope.for_engineer("conductor#1"), Scope.system()] do
      assert Authorizer.authorize(scope, :read_tech_lead_token) == {:error, :unauthorized}
    end
  end

  test "an Engineer may not start an Engineer, even on its own Card" do
    assert Authorizer.authorize(Scope.for_engineer("conductor#1"), :start_engineer, "conductor#1") ==
             {:error, :unauthorized}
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
