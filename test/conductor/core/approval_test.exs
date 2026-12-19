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
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.ValidSpec

  # A Card whose text breaks no rule of SpecValid (conductor#199), so its walk goes past DraftToBuild.
  @text """
  ### Now We Can
  The Owner reads the guide.

  ### Why It Matters
  The guide holds the rules.

  ### Story
  ```gherkin
  Feature: The Owner reads the guide
    Scenario: A read
      Given a guide
      When the Owner opens it
      Then the Owner sees its rules
  ```

  ### Success Criteria
  - Given a guide, when the Owner opens it, then the Owner sees its rules.

  ### Audit
  - **Reuse:** None: the plan adds no new module, table, Command, Check, Cause or Stage.

  ### Enforced Rules
  None.

  ### Implementation Plan
  Change `PHOENIX.md`.

  ### Out of Scope
  - Nothing.

  ### Closing Checklist
  - [ ] CI passing
  """

  @card %Card{card: "c#1", body: @text, labels: ["Building"]}
  @pull_request %PullRequest{
    card: "c#1",
    number: 1,
    head: "abc",
    ci: "pending",
    ci_commit: "abc",
    files: []
  }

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

    test "a Card that goes back to Draft loses its approval, and the next move approves it as it then stands" do
      edited = %{@card | body: String.replace(@text, "reads", "writes")}

      facts =
        moved()
        |> Facts.put(%Column{card: "c#1", column: "Draft"})
        |> Facts.put(edited)

      refute Map.has_key?(facts, :approved)

      facts = Facts.put(facts, %Column{card: "c#1", column: "Build"})
      assert facts.approved == edited
      assert Approval.changes(facts) == []
    end

    test "the order of the Facts does not count: the column after the text approves too" do
      facts = %{} |> Facts.put(@card) |> Facts.put(%Column{card: "c#1", column: "Build"})
      assert facts.approved == @card
    end
  end

  # conductor#560: one rule in Approval decides that the Owner moved the Card out of Draft: the Card is on the Board and
  # not in Draft. MovedIntoBuild passes on that approval, so no second list of columns answers the question again
  # (guides/architecture/loop-and-state.md, section 1, "so no two parts disagree").
  describe "one rule decides the Owner's approval, and MovedIntoBuild reads it (conductor#560)" do
    test "the Owner moves a Card into Build: Approval records the approval, and MovedIntoBuild passes" do
      draft = Facts.put(%{column: "Draft"}, @card)
      assert MovedIntoBuild.check(draft) == :fail

      build = Facts.put(draft, %Column{card: "c#1", column: "Build"})
      assert build.approved == @card
      assert MovedIntoBuild.check(build) == :pass
    end

    test "the Owner moves a Card back to Draft: Approval drops the approval, and MovedIntoBuild fails" do
      facts = Facts.put(moved(), %Column{card: "c#1", column: "Draft"})
      refute Map.has_key?(facts, :approved)
      assert MovedIntoBuild.check(facts) == :fail
    end

    test "a Card on no column of the Board: the StateKeeper's walk stops at MovedIntoBuild" do
      facts = Facts.put(moved(), %Column{card: "c#1", column: nil})
      refute Map.has_key?(facts, :approved)
      assert MovedIntoBuild.check(facts) == :fail

      assert {%{stage: :draft, check: MovedIntoBuild}, _results} =
               Lifecycle.walk("c#1", facts, %{})
    end

    test "each column of the Board after Draft approves, with no list of those columns" do
      for column <- ["Build", "Review", "Done"] do
        assert Facts.put(%{column: column}, @card).approved == @card
      end
    end

    test "Facts with no column, or with no text of the Card, have no approval" do
      # A saved row whose column the migration of conductor#79 removed restores with no approval, so the next Column
      # Fact changes the walk of the Card, and the CommandPicker picks its move again.
      refute Map.has_key?(Approval.approve(Map.delete(moved(), :column)), :approved)
      refute Map.has_key?(Approval.approve(%{column: "Build"}), :approved)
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

    test "the label matches by its full scoped name only: the old unscoped names are no change (conductor#216)" do
      facts = Facts.put(moved(), %{@card | labels: ["Building", "Irreversible", "irreversible"]})
      assert Approval.changes(facts) == []
    end

    test "the Irreversible label that comes after the move gives one change, and makes the Card wait on the merge" do
      facts = Facts.put(moved(), %{@card | labels: ["Building", "change/irreversible"]})

      assert [%{input: :label, key: "label:irreversible", text: text}] = Approval.changes(facts)
      assert text =~ "The Card waits on the Owner's merge."
    end

    test "the Irreversible label that goes after the move gives one change" do
      facts =
        %{column: "Build"}
        |> Facts.put(%{@card | labels: ["change/irreversible"]})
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

  describe "the locked files of each repo (conductor#99)" do
    # config/test.exs gives the repo `own-list` its own list, `X.md`, and the repo `b` no list. The Card's text is its
    # Story only, so it names no file.
    defp comment_of(card, files) do
      story = %{@card | card: card, body: "### Story\nThe Owner reads the guide.\n"}
      moved = Facts.put(%{column: "Build", pull_request: %{@pull_request | card: card}}, story)

      changed = Facts.put(moved, %{@pull_request | card: card, files: files})
      {walk, _results} = ValidSpec.walk(card, changed, %{})
      Enum.flat_map(Events.of_update(card, moved, changed, walk, walk), &CommandPicker.report/1)
    end

    test "a repo with its own list locks the files of its list, and no other" do
      assert [%{command: :report_change, card: "own-list#1", text: text}] =
               comment_of("own-list#1", ["X.md"])

      assert text =~ "changes the locked file `X.md`, which the Card did not name at the move"

      # The repo's own list replaces the app template's list.
      assert comment_of("own-list#1", ["AGENTS.md"]) == []
    end

    test "a repo with no list locks the files of the app template's list" do
      assert [%{command: :report_change, card: "b#1", text: text}] =
               comment_of("b#1", ["AGENTS.md"])

      assert text =~
               "changes the locked file `AGENTS.md`, which the Card did not name at the move"

      assert comment_of("b#1", ["X.md"]) == []
    end
  end

  describe "the comment of a change (unit)" do
    test "a change gives one InputChanged Event once, and its Command writes one comment" do
      saved = moved()
      at = "2026-12-03T07:00:00Z"

      facts =
        Facts.put(saved, %{@card | labels: ["Building", "change/irreversible"], updated_at: at})

      {walk, _results} = ValidSpec.walk("c#1", facts, %{})

      # The key holds the time of the Card's newest edit and the newest commit of its pull request.
      key = "label:irreversible@2026-12-03T07:00:00Z/abc"

      assert [%InputChanged{card: "c#1", key: ^key, text: text} = event] =
               Events.of_update("c#1", saved, facts, walk, walk)

      # The same change read again, after a later edit of the Card, gives no second Event.
      later = Facts.put(facts, %{facts.card | updated_at: "2026-12-03T08:00:00Z"})
      assert Events.of_update("c#1", facts, later, walk, walk) == []

      assert CommandPicker.report(event) == [
               %{
                 command: :report_change,
                 card: "c#1",
                 fingerprint: "c#1:changed:" <> key,
                 text: text
               }
             ]
    end

    test "a change that is undone and done again gives a second comment" do
      irreversible = %{@card | labels: ["Building", "change/irreversible"]}
      changed = Facts.put(moved(), %{irreversible | updated_at: "2026-12-03T07:00:00Z"})
      undone = Facts.put(changed, %{@card | updated_at: "2026-12-03T07:01:00Z"})
      again = Facts.put(undone, %{irreversible | updated_at: "2026-12-03T07:02:00Z"})
      {walk, _results} = ValidSpec.walk("c#1", again, %{})

      [first] = Events.of_update("c#1", moved(), changed, walk, walk)
      assert Events.of_update("c#1", changed, undone, walk, walk) == []
      [second] = Events.of_update("c#1", undone, again, walk, walk)

      assert [%{fingerprint: one}] = CommandPicker.report(first)
      assert [%{fingerprint: two}] = CommandPicker.report(second)
      assert one != two
    end

    test "a change of the Story or of the locked files keeps the Card in its Stage" do
      green = %{@pull_request | ci: "success"}
      before = Facts.put(moved(), green)
      {walk, _results} = ValidSpec.walk("c#1", before, %{})

      changed =
        before
        |> Facts.put(%{@card | body: String.replace(@text, "reads", "writes")})
        |> Facts.put(%{green | files: ["AGENTS.md"]})

      {changed_walk, _results} = ValidSpec.walk("c#1", changed, %{})
      assert changed_walk.stage == walk.stage

      # The walk stops at the code review of the newest commit, as before the change (conductor#165).
      assert changed_walk.fix == :review_code

      # Each change gives one InputChanged Event: one comment each.
      events = Events.of_update("c#1", before, changed, walk, changed_walk)
      assert [:story, :locked_file] == for(%InputChanged{key: key} <- events, do: input(key))
    end
  end

  # conductor#126: an Engineer may change a locked file only when the Card's Implementation Plan names it.
  describe "unnamed_locked_files/2" do
    test "a locked file that the Implementation Plan names is no longer listed" do
      card = %Card{
        card: "conductor#126",
        body: """
        ### Story
        It names PHOENIX.md here.

        ### Implementation Plan
        - `AGENTS.md`: link the new guide.

        ### Out of Scope
        - `engineering-guidelines.md`: card 9.
        """
      }

      assert Approval.unnamed_locked_files("conductor#126", card) == [
               "PHOENIX.md",
               "engineering-guidelines.md"
             ]
    end

    test "with no Card Fact, or no Implementation Plan, each locked file of the repo is listed" do
      all = ["AGENTS.md", "PHOENIX.md", "engineering-guidelines.md"]
      assert Approval.unnamed_locked_files("conductor#1", nil) == all

      assert Approval.unnamed_locked_files("conductor#1", %Card{
               card: "conductor#1",
               body: "AGENTS.md"
             }) == all
    end

    test "a Plan that is the last section of the Card counts to its end" do
      card = %Card{
        card: "conductor#2",
        body: "### Implementation Plan\n- PHOENIX.md and AGENTS.md"
      }

      assert Approval.unnamed_locked_files("conductor#2", card) == ["engineering-guidelines.md"]
    end
  end
end
