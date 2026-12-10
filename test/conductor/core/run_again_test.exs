defmodule Conductor.Core.RunAgainTest do
  @moduledoc """
  A request to run a Check again (conductor#204): the `RunAgain` Fact finds its Check by name and makes no atom, the
  walk drops the saved result of that Check, and the walk names the time of the request.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Events
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.CheckRanAgain
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.ValidSpec

  @red %PullRequest{card: "c#1", number: 1, head: "abc", ci: "failure", ci_commit: "abc"}

  describe "the Fact finds its Check by name" do
    test "a Check's name gives its module and the time as text" do
      assert RunAgain.new("c#1", "CodeReviewPassed", 1_764_800_000) ==
               {:ok, %RunAgain{card: "c#1", check: CodeReviewPassed, at: "1764800000"}}
    end

    test "a name of no Check gives the list of names, and makes no atom" do
      name = "NoSuchCheck#{System.unique_integer([:positive])}"

      assert {:error, {:unknown_check, names}} = RunAgain.new("c#1", name, 1)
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
      assert {%{stage: :review}, _results} = ValidSpec.walk("c#1", facts, saved)

      again = Map.put(facts, :run_again, %{CIGreen => "100"})
      {walk, results} = ValidSpec.walk("c#1", again, saved)

      assert walk == %{
               stage: :build,
               fix: :tell_engineer,
               fingerprint: "abc",
               check: CIGreen,
               again: "100"
             }

      assert results[CIGreen] == %{fingerprint: plain <> ":again-100", result: :fail}
    end

    test "a request for a Check that does not stop the walk leaves the walk as it is" do
      facts = %{column: "Build", pull_request: @red}
      {walk, _results} = ValidSpec.walk("c#1", facts, %{})

      assert {^walk, _results} =
               ValidSpec.walk("c#1", Map.put(facts, :run_again, %{CIEnded => "100"}), %{})
    end
  end

  describe "the Events of a request" do
    test "a walk that names a request gives CardChanged, then CheckRanAgain; another walk gives no CheckRanAgain" do
      card = %Card{card: "c#1", labels: [], updated_at: "2026-12-05T19:00:00Z"}
      facts = %{card: card, column: "Build", pull_request: @red, spec: []}
      {before, _results} = ValidSpec.walk("c#1", facts, %{})
      again = Facts.put(facts, %RunAgain{card: "c#1", check: CIGreen, at: "100"})
      {walk, _results} = ValidSpec.walk("c#1", again, %{})

      assert [%CardChanged{fix: :tell_engineer}, ran_again] =
               Events.of_update("c#1", facts, again, before, walk)

      assert %CheckRanAgain{card: "c#1", again: "100", commands: [command]} = ran_again
      assert %{command: :tell_engineer, fingerprint: "abc:again-100", again: "100"} = command
      assert [%CardChanged{}] = Events.of_update("c#1", %{}, facts, nil, before)
    end
  end
end
