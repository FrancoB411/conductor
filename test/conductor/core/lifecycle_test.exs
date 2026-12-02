defmodule Conductor.Core.LifecycleTest do
  @moduledoc "The walk of the three Transitions gives one Stage for one set of Facts (lib/conductor/core/lifecycle.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle

  @open %PullRequest{card: "c#1", number: 1, head: "abc", ci: "pending"}

  test "each set of Facts gives its Stage and the fix of the CheckStep that stops it" do
    assert Lifecycle.walk("c#1", %{}) == %{stage: :draft, fix: nil, fingerprint: nil}
    assert Lifecycle.walk("c#1", %{column: "Draft"}).stage == :draft

    assert Lifecycle.walk("c#1", %{column: "Build"}) ==
             %{stage: :build, fix: :start_engineer, fingerprint: "c#1:start_engineer"}

    assert Lifecycle.walk("c#1", %{column: "Build", pull_request: %PullRequest{card: "c#1"}}).stage ==
             :build

    # An open pull request whose CI runs keeps the Card in Build, with no fix: the walk stops at CIEnded (conductor#66).
    assert Lifecycle.walk("c#1", %{column: "Build", pull_request: @open}) == %{
             stage: :build,
             fix: nil,
             fingerprint: nil
           }

    # A red CI stops the walk at CIGreen, whose fix tells the Engineer about the newest commit (conductor#66).
    for red <- ["failure", "error"] do
      assert Lifecycle.walk("c#1", %{column: "Build", pull_request: %{@open | ci: red}}) ==
               %{stage: :build, fix: :tell_engineer, fingerprint: "abc"}
    end

    green = %{@open | ci: "success"}

    assert Lifecycle.walk("c#1", %{column: "Build", pull_request: green}) ==
             %{stage: :review, fix: :merge_pull_request, fingerprint: "abc"}

    assert Lifecycle.walk("c#1", %{column: "Build", pull_request: %{green | merged: true}}).stage ==
             :done
  end

  test "the same Facts always give the same Stage" do
    facts = %{column: "Build", pull_request: %{@open | ci: "success"}}
    assert Lifecycle.walk("c#1", facts) == Lifecycle.walk("c#1", facts)
  end
end
