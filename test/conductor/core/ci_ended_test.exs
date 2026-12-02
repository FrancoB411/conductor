defmodule Conductor.Core.CIEndedTest do
  @moduledoc """
  CIEnded passes only when CI ended, green or red, on the newest commit of the Card's pull request (conductor#66;
  lib/conductor/core/lifecycle/check_steps/ci_ended.ex).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.CheckSteps.CIEnded

  test "passes on success, failure and error, and fails on every state of a CI that runs or has not started" do
    for {ci, result} <- [
          {nil, :fail},
          {"", :fail},
          {"pending", :fail},
          {"warning", :fail},
          {"success", :pass},
          {"failure", :pass},
          {"error", :pass}
        ] do
      pull_request = %PullRequest{card: "c#1", number: 1, head: "abc", ci: ci}
      assert CIEnded.check(%{pull_request: pull_request}) == result, inspect(ci)
    end
  end

  test "a Card with no pull request fails, and no Command fixes it: Conductor waits" do
    assert CIEnded.check(%{}) == :fail
    assert CIEnded.fix() == nil
  end
end
