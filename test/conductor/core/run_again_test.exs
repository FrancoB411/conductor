defmodule Conductor.Core.RunAgainTest do
  @moduledoc """
  A request to run a Check again (conductor#204): the `RunAgain` Fact finds its Check by name and makes no atom, the
  walk drops the saved result of that Check, and the CommandPicker keys the fix with the time of the request.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed

  @red %PullRequest{card: "c#1", number: 1, head: "abc", ci: "failure"}

  describe "the Fact finds its Check by name" do
    test "a Check's name gives its module and the time as text" do
      assert Facts.run_again("c#1", "CodeReviewPassed", 1_764_800_000) ==
               {:ok, %RunAgain{card: "c#1", check: CodeReviewPassed, at: "1764800000"}}
    end

    test "a name of no Check gives the list of names, and makes no atom" do
      name = "NoSuchCheck#{System.unique_integer([:positive])}"

      assert {:error, {:unknown_check, names}} = Facts.run_again("c#1", name, 1)
      assert names == Enum.sort(names)
      assert "CodeReviewPassed" in names and "CIGreen" in names
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end

    test "the names are each Check of the Transitions, once" do
      assert length(RunAgain.names()) == length(Lifecycle.checks())

      for check <- Lifecycle.checks() do
        name = check |> Module.split() |> List.last()
        assert name in RunAgain.names()
      end
    end

    test "a second request keeps the newest time of each Check" do
      facts =
        %{}
        |> Facts.put(%RunAgain{card: "c#1", check: CIGreen, at: "1"})
        |> Facts.put(%RunAgain{card: "c#1", check: CIEnded, at: "2"})
        |> Facts.put(%RunAgain{card: "c#1", check: CIGreen, at: "3"})

      assert facts.run_again == %{CIGreen => "3", CIEnded => "2"}
    end
  end

  describe "the walk drops the saved result" do
    test "a saved result stays until a request names its Check, and then the Check runs again" do
      facts = %{column: "Build", pull_request: @red}
      plain = Fingerprinter.fingerprint(CIGreen, facts)
      # A wrong saved Pass: CI ended red. The walk reuses it while no request names CIGreen.
      saved = %{CIGreen => %{fingerprint: plain, result: :pass}}
      assert {%{stage: :review}, _results} = Lifecycle.walk("c#1", facts, saved)

      again = Map.put(facts, :run_again, %{CIGreen => "100"})
      {walk, results} = Lifecycle.walk("c#1", again, saved)

      assert walk == %{stage: :build, fix: :tell_engineer, fingerprint: "abc", again: "100"}
      assert results[CIGreen] == %{fingerprint: plain <> ":again-100", result: :fail}
    end

    test "a request for a Check that does not stop the walk leaves the walk as it is" do
      facts = %{column: "Build", pull_request: @red}
      {walk, _results} = Lifecycle.walk("c#1", facts, %{})

      assert {^walk, _results} =
               Lifecycle.walk("c#1", Map.put(facts, :run_again, %{CIEnded => "100"}), %{})
    end
  end

  describe "the CommandPicker keys the fix with the time" do
    test "the fix's fingerprint ends with the time; the other Commands keep theirs" do
      event = %CardChanged{
        card: "c#1",
        stage: :review,
        fix: :review_code,
        fingerprint: "abc",
        column: "Review",
        head: "abc",
        again: "100"
      }

      assert CommandPicker.pick(event) == [
               %{command: :review_code, card: "c#1", fingerprint: "abc:again-100", head: "abc"}
             ]

      assert CommandPicker.pick(%{event | again: nil}) == [
               %{command: :review_code, card: "c#1", fingerprint: "abc", head: "abc"}
             ]
    end

    test "a request with no fix to run picks no fix" do
      event = %CardChanged{card: "c#1", stage: :build, column: "Build", again: "100"}

      assert CommandPicker.pick(event) == [
               %{command: :start_engineer, card: "c#1", fingerprint: "c#1:start_engineer"}
             ]
    end
  end
end
