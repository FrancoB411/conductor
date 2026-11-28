defmodule Conductor.ScopeTest do
  @moduledoc "A Scope holds who acts: the Account and its Role, or the system (lib/conductor/scope.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Scope

  @not_account_roles [:system, :admin]

  test "for_account/2 holds the Account and its Role" do
    assert %Scope{account: "dendral-tech-lead", role: :tech_lead} =
             Scope.for_account("dendral-tech-lead", :tech_lead)

    for role <- [:owner, :tech_lead, :engineer] do
      assert %Scope{account: "a", role: ^role} = Scope.for_account("a", role)
    end
  end

  test "system/0 has the Role system and no Account" do
    assert %Scope{account: nil, role: :system} = Scope.system()
  end

  test "for_account/2 refuses the system Role and a Role that does not exist" do
    # The Roles come from a list, so the type checker does not refuse the call before it runs.
    for role <- @not_account_roles do
      assert_raise FunctionClauseError, fn -> Scope.for_account("a", role) end
    end
  end
end
