defmodule Conductor.Core.ApprovalTest do
  @moduledoc """
  The Owner's move into Build approves the Card as it stands, and each later change of an approved input gives one
  comment on the Card, which stays in its Stage (conductor#84; lib/conductor/core/approval.ex).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Approval
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle

  @text """
  ### Story
  ```gherkin
  Feature: The Owner reads the guide
  ```

  ### Implementation Plan
  Change `PHOENIX.md`.

  ### Closing Checklist
  - [ ] CI passing
  """

  @card %Card{card: "c#1", body: @text, labels: ["Building"]}
  @pull_request %PullRequest{card: "c#1", number: 1, head: "abc", ci: "pending", files: []}

  defp input("story:" <> _digest), do: :story
  defp input("locked_file:" <> _file), do: :locked_file

  # The Facts of a Card that the Owner moved into Build, with its pull request.
  defp moved, do: Facts.put(%{column: "Build", pull_request: @pull_request}, @card)

  describe "approve/1" do
    test "the move into Build records the Card as it stands, once" do
      facts = moved()
      assert facts.approved == @card

      # A later text does not replace the approval.
      later = Facts.put(facts, %{@card | body: "Another text."})
      assert later.approved == @card
    end

    test "a Card in Draft, or one whose text Conductor has not read, has no approval" do
      refute Map.has_key?(Facts.put(%{column: "Draft"}, @card), :approved)
      refute Map.has_key?(Facts.put(%{}, %Column{card: "c#1", column: "Build"}), :approved)
    end

    test "the order of the Facts does not count: the column after the text approves too" do
      facts = %{} |> Facts.put(@card) |> Facts.put(%Column{card: "c#1", column: "Build"})
      assert facts.approved == @card
    end
  end

  describe "changes/1" do
    test "no change since the move gives no change" do
      assert Approval.changes(moved()) == []
    end

    test "a change of the Story gives one change that names the Story" do
      facts = Facts.put(moved(), %{@card | body: String.replace(@text, "reads", "writes")})
      assert [%{input: :story, text: text}] = Approval.changes(facts)
      assert text =~ "The Story of this Card changed after the move."
      assert text =~ "The Card goes on. The Owner stops the Card with a move back to Draft."
    end

    test "a change outside the Story, or of line ends and spaces only, gives no change" do
      checked = String.replace(@text, "- [ ] CI passing", "- [x] CI passing")
      assert Approval.changes(Facts.put(moved(), %{@card | body: checked})) == []

      crlf = String.replace(@text, "\n", "  \r\n")
      assert Approval.changes(Facts.put(moved(), %{@card | body: crlf})) == []
    end

    test "the Irreversible label that comes after the move gives one change, and makes the Card wait on the merge" do
      facts = Facts.put(moved(), %{@card | labels: ["Building", "Irreversible"]})

      assert [%{input: :label, key: "label:irreversible", text: text}] = Approval.changes(facts)
      assert text =~ "The Card waits on the Owner's merge."
    end

    test "the Irreversible label that goes after the move gives one change" do
      facts =
        %{column: "Build"}
        |> Facts.put(%{@card | labels: ["Irreversible"]})
        |> Facts.put(@card)

      assert [%{input: :label, key: "label:reversible"}] = Approval.changes(facts)
    end

    test "a locked file that the Card did not name gives one change for each file; a named one gives none" do
      files = ["PHOENIX.md", "AGENTS.md", "engineering-guidelines.md", "lib/conductor.ex"]
      facts = Facts.put(moved(), %{@pull_request | files: files})

      assert [
               %{input: :locked_file, key: "locked_file:AGENTS.md", text: agents},
               %{input: :locked_file, key: "locked_file:engineering-guidelines.md"}
             ] = Approval.changes(facts)

      assert agents =~
               "changes the locked file `AGENTS.md`, which the Card did not name at the move"
    end
  end

  describe "the comment of a change (unit)" do
    test "a change gives one InputChanged Event once, and its Command writes one comment" do
      saved = moved()
      facts = Facts.put(saved, %{@card | labels: ["Building", "Irreversible"]})
      {walk, _results} = Lifecycle.walk("c#1", facts, %{})

      assert [%InputChanged{card: "c#1", key: "label:irreversible", text: text} = event] =
               Events.of_update("c#1", saved, facts, walk, walk)

      # The same change read again gives no second Event.
      assert Events.of_update("c#1", facts, facts, walk, walk) == []

      assert CommandPicker.report(event) == [
               %{
                 command: :report_change,
                 card: "c#1",
                 fingerprint: "c#1:changed:label:irreversible",
                 text: text
               }
             ]
    end

    test "a change of the Story or of the locked files keeps the Card in its Stage" do
      green = %{@pull_request | ci: "success"}
      before = Facts.put(moved(), green)
      {walk, _results} = Lifecycle.walk("c#1", before, %{})

      changed =
        before
        |> Facts.put(%{@card | body: String.replace(@text, "reads", "writes")})
        |> Facts.put(%{green | files: ["AGENTS.md"]})

      {changed_walk, _results} = Lifecycle.walk("c#1", changed, %{})
      assert changed_walk.stage == walk.stage
      assert changed_walk.fix == :merge_pull_request

      # Each change gives one InputChanged Event: one comment each.
      events = Events.of_update("c#1", before, changed, walk, changed_walk)
      assert [:story, :locked_file] == for(%InputChanged{key: key} <- events, do: input(key))
    end
  end
end
