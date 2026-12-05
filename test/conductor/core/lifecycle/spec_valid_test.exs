defmodule Conductor.Core.Lifecycle.SpecValidTest do
  # conductor#199: SpecValid passes a Card whose text breaks no rule, and the walk keeps a Card that fails in Draft.
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Test.CardText

  # The Facts of a Card in Build with `body` as its text, put as the StateKeeper puts them.
  defp moved(body) do
    %{}
    |> Facts.put(%Column{card: "c#1", column: "Build"})
    |> Facts.put(%Card{card: "c#1", body: body})
  end

  test "a Card whose text breaks no rule passes, and the walk goes on to Build" do
    facts = moved(CardText.valid())
    assert facts.spec == []
    assert SpecValid.check(facts) == :pass
    assert {%{stage: :build}, _results} = Lifecycle.walk("c#1", facts, %{})
  end

  test "a Card whose text breaks a rule fails with no fix, so the walk keeps it in Draft" do
    facts = moved(CardText.valid(drop: "Why It Matters"))
    assert facts.spec == ["no section ### Why It Matters"]
    assert SpecValid.check(facts) == :fail
    assert SpecValid.fix() == nil

    assert {%{stage: :draft, fix: nil, fingerprint: nil}, %{SpecValid => %{result: :fail}}} =
             Lifecycle.walk("c#1", facts, %{})
  end

  test "Zero: with no text read yet, it fails; a merged pull request passes it" do
    assert SpecValid.check(%{column: "Build"}) == :fail

    merged = %PullRequest{card: "c#1", number: 1, head: "abc", ci: "success", merged: true}
    assert SpecValid.check(%{spec: ["no section ### Story"], pull_request: merged}) == :pass
  end

  test "a fixed text passes on the next walk: the saved Fail does not stay" do
    {_walk, saved} = Lifecycle.walk("c#1", moved("### Story"), %{})
    assert %{SpecValid => %{result: :fail}} = saved

    assert {%{stage: :build}, %{SpecValid => %{result: :pass}}} =
             Lifecycle.walk("c#1", moved(CardText.valid()), saved)
  end
end
