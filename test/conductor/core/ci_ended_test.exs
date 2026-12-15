defmodule Conductor.Core.CIEndedTest do
  @moduledoc """
  CIEnded passes only when CI ended, green or red, on the newest commit of the Card's pull request, and gives Wait
  while CI runs or waits in the queue (conductor#66, conductor#470;
  lib/conductor/core/lifecycle/checks/ci_ended.ex).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.CIEnded

  test "passes on success, failure and error, and gives Wait on every state of a CI that runs or has not started" do
    for {ci, result} <- [
          {nil, :wait},
          {"", :wait},
          {"pending", :wait},
          {"warning", :wait},
          {"success", :pass},
          {"failure", :pass},
          {"error", :pass}
        ] do
      pull_request = %PullRequest{card: "c#1", number: 1, head: "abc", ci: ci}
      assert CIEnded.check(%{pull_request: pull_request}) == result, inspect(ci)
    end
  end

  test "a Card with no pull request gives Wait, and no Command fixes it: Conductor waits" do
    assert CIEnded.check(%{}) == :wait
    assert CIEnded.fix() == nil
  end
end
