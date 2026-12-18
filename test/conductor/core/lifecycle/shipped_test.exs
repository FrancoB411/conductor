defmodule Conductor.Core.Lifecycle.ShippedTest do
  @moduledoc """
  The Check Shipped (dendral/conductor#514; lib/conductor/core/lifecycle/checks/shipped.ex): its result for each state
  of the merge commit, and its place in the Check template. Unit level: pure functions of Facts.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.Shipped

  @merged %PullRequest{card: "c#1", number: 1, head: "c0ffee1", merged: true, merge_commit: "m1"}

  test "passes a Card with no smoke test at once, whatever the merge commit gives" do
    assert Shipped.check(%{pull_request: %{@merged | merge_ci: "failure"}}) == :pass
  end

  test "passes a green merge commit, fails a red one, and waits for one that has not reported" do
    results =
      for ci <- ["success", "failure", "error", "pending", nil],
          do: Shipped.check(%{smoke: true, pull_request: %{@merged | merge_ci: ci}})

    assert results == [:pass, :fail, :fail, :wait, :wait]
  end

  test "has no fix, and waits on outside work: the smoke tests on master" do
    assert Shipped.fix() == nil
    assert Shipped.outside_work?()
    assert Shipped.facts() == [:pull_request, :smoke]
  end
end
