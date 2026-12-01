defmodule Conductor.ScopeTest do
  @moduledoc "A Scope holds who acts: the Account and its Role, or the system (lib/conductor/scope.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Scope

  test "system/0 has the Role system and no Account" do
    assert %Scope{account: nil, role: :system} = Scope.system()
  end
end
