defmodule Conductor.Core.ApprovalTest do
  @moduledoc """
  The Owner's move into Build approves the Card as it stands, and each later change of an approved input gives one
  comment on the Card, which stays in its Stage (conductor#84; lib/conductor/core/approval.ex). The approval of each move
  is a marker comment of Conductor on the Card, and Conductor reads the approval back from it (conductor#543).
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

  @irreversible "change/irreversible"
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

  # The Facts of a Card that the Owner moved into Build, with its pull request, before the GitHost Sensor read
  # Conductor's comments on it.
  defp moved(card \\ "c#1"),
    do:
      Facts.put(
        %{column: "Build", pull_request: %{@pull_request | card: card}},
        %{@card | card: card}
      )

  # The GitHost Sensor reads `comments`, the texts of Conductor's comments on the Card, oldest first.
  defp read(facts, comments), do: Facts.put(facts, Approval.marker(facts.card.card, comments, []))

  # Conductor writes the comment of each InputChanged Event of `facts` after `comments`.
  defp write(facts, comments),
    do: comments ++ for(event <- InputChanged.of(facts.card.card, %{}, facts), do: event.text)

  # One read of the Card, its comments written, and the next read of them: the walk of two Poller passes.
  defp pass({facts, comments}) do
    facts = read(facts, comments)
    comments = write(facts, comments)
    {read(facts, comments), comments}
  end

  # The Facts of a moved Card whose approval comment Conductor wrote and read back, and its comments.
  defp approved, do: pass({moved(), []})

  # The approved inputs of `card` as a move into Build approves it, before Conductor writes its marker.
  defp inputs(%Card{} = card), do: Approval.approve(%{column: "Build", card: card}).approved

  defp labelled(labels), do: %{@card | labels: labels}

  describe "approve/1" do
    test "the move into Build approves the Card as it stands, and its approval marker then gives the approval" do
      facts = moved()
      assert %{key: nil, irreversible: false, named: ["PHOENIX.md"]} = facts.approved

      # The first read of Conductor's comments finds no approval: the one change is the approval itself.
      read = read(facts, [])
      assert [%{input: :approved, key: "approved:1", text: text}] = Approval.changes(read)

      assert text =~
               "<!-- approved-input-changed input=approved key=approved:1 story=#{facts.approved.story} "

      assert text =~ "label=reversible named=PHOENIX.md -->"
      assert text =~ "the Owner moved this Card into Build"

      # The read of that comment gives the same inputs, with the key of the marker.
      {approved, _comments} = approved()
      assert approved.approved == %{facts.approved | key: "approved:1"}
      assert Approval.changes(approved) == []

      # A later text does not replace the approval.
      later = Facts.put(approved, %{@card | body: "Another text."})
      assert later.approved == approved.approved
    end

    test "a Card in Draft, or one whose text Conductor has not read, has no approval" do
      refute Map.has_key?(Facts.put(%{column: "Draft"}, @card), :approved)
      refute Map.has_key?(Facts.put(%{}, %Column{card: "c#1", column: "Build"}), :approved)
    end

    test "an empty start reads the same approval from the Card's comments" do
      {facts, comments} = approved()

      restarted =
        %{}
        |> Facts.put(%Column{card: "c#1", column: "Build"})
        |> Facts.put(@pull_request)
        |> Facts.put(@card)
        |> read(comments)

      assert restarted.approved == facts.approved
      assert InputChanged.of("c#1", %{}, restarted) == []
    end

    test "a Card that goes back to Draft withdraws its approval marker, and the next move writes a new one" do
      edited = %{@card | body: String.replace(@text, "reads", "writes")}
      {facts, comments} = approved()

      draft =
        facts
        |> Facts.put(%Column{card: "c#1", column: "Draft"})
        |> Facts.put(edited)
        |> read(comments)

      refute Map.has_key?(draft, :approved)
      assert draft.withdrawn == "approved:1"

      {build, comments} =
        pass({Facts.put(draft, %Column{card: "c#1", column: "Build"}), comments})

      assert length(comments) == 2
      assert build.approved == %{inputs(edited) | key: "approved:2"}
      assert Approval.changes(build) == []
    end

    # conductor#740: the Owner moved the Card to Draft and into Build again between two reads, so no read saw Draft.
    test "an approval whose marker a later move ended goes, and the Card as it stands gives a new one" do
      edited = %{@card | body: String.replace(@text, "reads", "writes")}
      {facts, comments} = approved()

      history = [
        %{by: "conductor", comment: hd(comments)},
        %{by: "the-owner", comment: nil}
      ]

      read =
        facts
        |> Facts.put(edited)
        |> Facts.put(Approval.marker("c#1", comments, history))

      assert read.approved == inputs(edited)
      assert [%{input: :approved, key: "approved:2"}] = Approval.changes(read)
    end

    test "the order of the Facts does not count: the column after the text approves too" do
      facts = %{} |> Facts.put(@card) |> Facts.put(%Column{card: "c#1", column: "Build"})
      assert facts.approved == inputs(@card)
    end

    test "no change comes before the GitHost Sensor reads Conductor's comments" do
      assert Approval.changes(moved()) == []
      assert Approval.changes(Facts.put(moved(), labelled([@irreversible]))) == []
    end
  end

  describe "marker/3" do
    test "the newest approval counts, with the keys of the changes reported after it" do
      {facts, comments} = approved()
      comments = write(Facts.put(facts, labelled(["Building", @irreversible])), comments)

      old = "<!-- approved-input-changed input=story -->\nA comment written before conductor#543."

      assert %{approval: %{key: "approved:1"}, reported: ["label:irreversible"], moves: 1} =
               Approval.marker("c#1", [old | comments], [])

      # A second approval: the changes before it count no more.
      second = String.replace(hd(comments), "key=approved:1 ", "key=approved:2 ")

      assert %{approval: %{key: "approved:2"}, reported: [], moves: 2} =
               Approval.marker("c#1", comments ++ [second], [])
    end

    # conductor#652: the Owner's grant of the merge counts for the newest approval only.
    test "a merge marker after the approval grants the merge; a merge marker before any approval counts not" do
      {_facts, comments} = approved()
      grant = Approval.merge_text("c#1", "approved:1", "merge c#1")

      assert Approval.marker("c#1", [grant], []) == %{
               card: "c#1",
               approval: nil,
               reported: [],
               moves: 0,
               irreversible: false
             }

      assert %{approval: %{merge: true}} = Approval.marker("c#1", comments ++ [grant], [])
      assert %{approval: approval} = Approval.marker("c#1", [grant | comments], [])
      refute Map.has_key?(approval, :merge)
    end

    # conductor#740: Gitea's timeline of the Card holds its comments and its moves in order.
    test "a person's move after the approval ends it with its grant; a move of Conductor, or before it, does not" do
      {_facts, [approval]} = approved()
      comments = [approval, Approval.merge_text("c#1", "approved:1", "merge c#1")]
      [written, granted] = for text <- comments, do: %{by: "conductor", comment: text}
      [person, conductor] = for by <- ["the-owner", "conductor"], do: %{by: by, comment: nil}
      said = %{by: "the-owner", comment: "Looks good."}

      for history <- [
            [],
            [person],
            [person, written, granted],
            [person, written, said, granted, conductor, said]
          ] do
        assert %{approval: %{key: "approved:1", merge: true}} =
                 Approval.marker("c#1", comments, history)
      end

      # A copy of the approval after the move, by any account, does not bring it back.
      for history <- [
            [person, written, granted, person],
            [person, written, person, granted],
            [person, written, granted, conductor, person, person, conductor],
            [person, written, granted, person, %{written | by: "engineer-740"}],
            [person, written, granted, person, written]
          ] do
        assert Approval.marker("c#1", comments, history) ==
                 %{card: "c#1", approval: nil, reported: [], moves: 1, irreversible: false}
      end
    end

    test "a Card with no comment of Conductor has no approval" do
      assert Approval.marker("c#1", [], []) == %{
               card: "c#1",
               approval: nil,
               reported: [],
               moves: 0,
               irreversible: false
             }
    end

    # conductor#759: a change of a label by any account is no move, so it ends no approval.
    test "a label change after the approval keeps the approval, and marks the Card as once Irreversible" do
      {_facts, [approval]} = approved()
      written = %{by: "conductor", comment: approval}
      changed = %{by: "the-owner", label: @irreversible}

      assert %{approval: %{key: "approved:1"}, irreversible: true} =
               Approval.marker("c#1", [approval], [written, changed])

      assert %{approval: %{key: "approved:1"}, irreversible: false} =
               Approval.marker("c#1", [approval], [written, %{changed | label: "Building"}])
    end

    # conductor#759: after a rename of the label, the history names it by its new name.
    test "after a rename of the label, Conductor's own comments still prove that the Card had it" do
      renamed = [%{by: "conductor", label: "change/renamed"}]
      {_facts, [approval]} = pass({Facts.put(%{column: "Build"}, labelled([@irreversible])), []})
      assert %{irreversible: true} = Approval.marker("c#1", [approval], renamed)

      # The label came after the approval: the comment of that change proves it, also after a later approval.
      {facts, comments} = approved()
      [first, change] = write(Facts.put(facts, labelled([@irreversible])), comments)
      second = String.replace(first, "key=approved:1 ", "key=approved:2 ")
      assert %{irreversible: true} = Approval.marker("c#1", [first, change], renamed)

      assert %{irreversible: true, reported: []} =
               Approval.marker("c#1", [first, change, second], renamed)
    end
  end

  # conductor#759: once Irreversible, the Owner approves the merge.
  describe "irreversible?/1" do
    test "is true for the label now, at the approval or in the history, and false for a Card that never had it" do
      history = Approval.marker("c#1", [], [%{by: "conductor", label: @irreversible}])

      refute Approval.irreversible?(%{})
      refute Approval.irreversible?(moved())
      assert Approval.irreversible?(%{card: labelled([@irreversible])})
      assert Approval.irreversible?(%{approved: inputs(labelled([@irreversible])), card: @card})
      assert Approval.irreversible?(%{approval_marker: history, card: @card})
      assert Approval.irreversible?(%{approval_marker: history})
    end

    test "Facts.put/2 keeps the answer as the :irreversible Fact, and no key for a Card that never had the label" do
      refute Map.has_key?(moved(), :irreversible)
      history = Approval.marker("c#1", [], [%{by: "conductor", label: @irreversible}])
      assert %{irreversible: true} = Facts.put(moved(), history)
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
      assert build.approved == inputs(@card)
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
        assert Facts.put(%{column: column}, @card).approved == inputs(@card)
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
      {facts, _comments} = approved()
      assert Approval.changes(facts) == []
    end

    test "a change of the Story gives one change that names the Story" do
      {facts, _comments} = approved()
      facts = Facts.put(facts, %{@card | body: String.replace(@text, "reads", "writes")})
      assert [%{input: :story, key: "story:" <> _digest, text: text}] = Approval.changes(facts)
      assert text =~ "<!-- approved-input-changed input=story key=story:"
      assert text =~ "The Story of this Card changed after the move."
      assert text =~ "The Card goes on. The Owner stops the Card with a move back to Draft."
    end

    test "a change outside the Story, or of line ends and spaces only, gives no change" do
      {facts, _comments} = approved()
      checked = String.replace(@text, "- [ ] CI passing", "- [x] CI passing")
      assert Approval.changes(Facts.put(facts, %{@card | body: checked})) == []

      crlf = String.replace(@text, "\n", "  \r\n")
      assert Approval.changes(Facts.put(facts, %{@card | body: crlf})) == []
    end

    test "the label matches by its full scoped name only: the old unscoped names are no change (conductor#216)" do
      {facts, _comments} = approved()
      facts = Facts.put(facts, labelled(["Building", "Irreversible", "irreversible"]))
      assert Approval.changes(facts) == []
    end

    test "the Irreversible label that comes after the move gives one change, and makes the Card wait on the merge" do
      {facts, _comments} = approved()
      facts = Facts.put(facts, labelled(["Building", @irreversible]))

      assert [%{input: :label, key: "label:irreversible", text: text}] = Approval.changes(facts)
      assert text =~ "The Card waits on the Owner's merge."
    end

    test "the Irreversible label that goes after the move gives one change" do
      {facts, [approval]} = pass({Facts.put(%{column: "Build"}, labelled([@irreversible])), []})
      assert approval =~ "label=irreversible "

      facts = Facts.put(facts, @card)
      assert [%{input: :label, key: "label:reversible"}] = Approval.changes(facts)
    end

    test "a locked file that the Card did not name gives one change for each file; a named one gives none" do
      files = ["PHOENIX.md", "AGENTS.md", "engineering-guidelines.md", "lib/conductor.ex"]
      {facts, _comments} = approved()
      facts = Facts.put(facts, %{@pull_request | files: files})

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
      facts = Facts.put(%{column: "Build", pull_request: %{@pull_request | card: card}}, story)
      {moved, _comments} = pass({facts, []})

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
    test "a change gives one InputChanged Event until its comment is read back, and its Command writes one comment" do
      {saved, comments} = approved()
      facts = Facts.put(saved, labelled(["Building", @irreversible]))
      {walk, _results} = ValidSpec.walk("c#1", facts, %{})

      # The key names the change with no time, so the comment of the change holds the same key.
      assert [%InputChanged{card: "c#1", key: "label:irreversible", text: text} = event] =
               Events.of_update("c#1", saved, facts, walk, walk)

      assert CommandPicker.report(event) == [
               %{
                 command: :report_change,
                 card: "c#1",
                 fingerprint: "c#1:changed:label:irreversible",
                 text: text
               }
             ]

      # The same change read again, after a later edit of the Card, gives the same Event: ObanUniqueJob drops it.
      later = Facts.put(facts, %{facts.card | updated_at: "2026-12-03T08:00:00Z"})
      assert [^event] = Events.of_update("c#1", facts, later, walk, walk)

      # Once the GitHost Sensor reads the comment back, the change gives no Event.
      read = read(later, comments ++ [text])
      assert Events.of_update("c#1", later, read, walk, walk) == []
    end

    test "a change of the Story or of the locked files keeps the Card in its Stage" do
      green = %{@pull_request | ci: "success"}
      {approved, _comments} = approved()
      before = Facts.put(approved, green)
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
