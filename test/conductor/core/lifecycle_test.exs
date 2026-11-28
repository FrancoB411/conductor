defmodule Conductor.Core.LifecycleTest do
  @moduledoc "The walk of the three Transitions gives one Stage for one set of Facts (lib/conductor/core/lifecycle.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle

  @open %PullRequest{card: "c#1", number: 1, head: "abc", ci: "pending"}

  test "each set of Facts gives its Stage and the fix of the CheckStep that stops it" do
    assert Lifecycle.walk(%{}) == %{stage: :draft, fix: nil, fingerprint: nil}
    assert Lifecycle.walk(%{column: "Draft"}).stage == :draft
    assert Lifecycle.walk(%{column: "Build"}).stage == :build

    assert Lifecycle.walk(%{column: "Build", pull_request: %PullRequest{card: "c#1"}}).stage ==
             :build

    assert Lifecycle.walk(%{column: "Build", pull_request: @open}) == %{
             stage: :review,
             fix: nil,
             fingerprint: nil
           }

    green = %{@open | ci: "success"}

    assert Lifecycle.walk(%{column: "Build", pull_request: green}) ==
             %{stage: :review, fix: :merge_pull_request, fingerprint: "abc"}

    assert Lifecycle.walk(%{column: "Build", pull_request: %{green | merged: true}}).stage ==
             :done
  end

  test "the same Facts always give the same Stage" do
    facts = %{column: "Build", pull_request: %{@open | ci: "success"}}
    assert Lifecycle.walk(facts) == Lifecycle.walk(facts)
  end
end
