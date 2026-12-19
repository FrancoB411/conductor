defmodule Conductor.Core.FingerprinterTest do
  @moduledoc """
  The Fingerprinter is pure (conductor#71): the same Check and Facts always give the same `v1:` hash, a change of a
  named Fact gives a new one, and a Fact the Check does not name changes nothing (lib/conductor/core/fingerprinter.ex).
  The key of a fix Command changes with each of its input params, and with nothing else (conductor#574).
  """

  use ExUnit.Case, async: true

  alias Conductor.CardTextCheck
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged

  @pull_request %PullRequest{card: "c#1", number: 7, head: "c1", ci: "success"}

  test "Zero: a Check with none of its Facts gives a v1 hash" do
    assert Fingerprinter.fingerprint(CIGreen, %{}) =~ ~r/\Av1:[0-9a-f]{64}\z/

    refute Fingerprinter.fingerprint(CIGreen, %{}) ==
             Fingerprinter.fingerprint(CIGreen, %{pull_request: @pull_request})
  end

  test "One: the same Check and Facts give the same hash on every call" do
    facts = %{pull_request: @pull_request}
    assert Fingerprinter.fingerprint(CIGreen, facts) == Fingerprinter.fingerprint(CIGreen, facts)
  end

  test "Many: a change of any field of a named Fact gives a new hash" do
    base = Fingerprinter.fingerprint(CIGreen, %{pull_request: @pull_request})

    for change <- [[ci: "failure"], [head: "c2"], [number: 8], [merged: true]] do
      refute Fingerprinter.fingerprint(CIGreen, %{pull_request: struct!(@pull_request, change)}) ==
               base
    end
  end

  test "Simple: a Fact the Check does not name changes nothing" do
    facts = %{pull_request: @pull_request}

    assert Fingerprinter.fingerprint(CIGreen, Map.put(facts, :column, "Review")) ==
             Fingerprinter.fingerprint(CIGreen, facts)
  end

  test "Interfaces: two Checks that read the same Facts give two hashes" do
    facts = %{pull_request: @pull_request}

    refute Fingerprinter.fingerprint(CIGreen, facts) ==
             Fingerprinter.fingerprint(PullRequestMerged, facts)
  end

  test "Boundaries: line ends and spaces at the end of a line change nothing; other spaces do" do
    hash = &Fingerprinter.fingerprint(CardTextCheck, %{card_text: &1})

    assert hash.("a\nb\n") == hash.("a \r\nb  \r\n")
    assert hash.("a\nb") == hash.("a\nb   ")
    refute hash.("a b") == hash.("ab")
    refute hash.("a\nb") == hash.(" a\nb")
  end

  test "Boundaries: the order of the keys of a map changes nothing" do
    one = Map.new([{"a", 1}, {"b", 2}])
    other = Map.new([{"b", 2}, {"a", 1}])

    assert Fingerprinter.fingerprint(CardTextCheck, %{card_text: one}) ==
             Fingerprinter.fingerprint(CardTextCheck, %{card_text: other})
  end

  test "Many: a Fact that holds a list keeps its order, and each text in it changes like a single text" do
    hash = &Fingerprinter.fingerprint(CardTextCheck, %{card_text: &1})

    assert hash.(["a", "b\n"]) == hash.(["a ", "b \r\n"])
    refute hash.(["a", "b"]) == hash.(["b", "a"])
  end

  test "Interfaces: a Fact that holds a date or a time gives a hash, and a new time gives a new hash" do
    hash = &Fingerprinter.fingerprint(CardTextCheck, %{card_text: &1})
    at = ~U[2026-12-02 16:33:19.123456Z]

    for value <- [at, DateTime.to_naive(at), DateTime.to_date(at), DateTime.to_time(at)],
        do: assert(hash.(%{at: value}) =~ ~r/\Av1:/)

    refute hash.(%{at: at}) == hash.(%{at: DateTime.add(at, 1)})
  end

  # conductor#574: a fix Command runs once for each new input (its fingerprint).
  @update %{
    command: :update_branch,
    card: "c#1",
    fingerprint: "v1:check",
    head: "34af8445",
    master: "5cdb0c65",
    fix: true
  }
  @input [:head, :master]

  test "Many: two fix Commands whose input params differ in one value give two keys; the same params give one" do
    key = Fingerprinter.key(@update, @input)
    assert key =~ ~r/\Av1:[0-9a-f]{64}\z/
    assert Fingerprinter.key(@update, @input) == key
    refute Fingerprinter.key(%{@update | master: "d8074a4c"}, @input) == key
    refute Fingerprinter.key(%{@update | head: "c2"}, @input) == key
    refute Fingerprinter.key(%{@update | command: :merge_pull_request}, @input) == key
  end

  test "Simple: a param that is no input, such as the Card text, and the fingerprint the Command carries change nothing" do
    key = Fingerprinter.key(@update, @input)

    assert Fingerprinter.key(%{@update | fingerprint: "v1:other check"}, @input) == key
    assert Fingerprinter.key(Map.put(@update, :text, "The Card text, edited."), @input) == key
  end

  test "Interfaces: a request to run the Check again adds its time to the key; a Command that is no fix keeps its key" do
    assert Fingerprinter.key(Map.put(@update, :again, "1766124240"), @input) ==
             Fingerprinter.key(@update, @input) <> ":again-1766124240"

    assert Fingerprinter.key(Map.delete(@update, :fix), @input) == "v1:check"
  end

  test "no shortcut of the fingerprint of MergePullRequest stays in lib/ (ADR 0003)" do
    for file <- Path.wildcard("lib/**/*.{ex,exs}"),
        do: refute(File.read!(file) =~ "shortcut: the fingerprint", file)
  end
end
