defmodule Conductor.Core.NoticesTest do
  @moduledoc """
  Core decides which Inputs of a Card in Build reach its Engineer, when and once (lib/conductor/core/notices.ex,
  conductor#57).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Comments
  alias Conductor.Core.Notices
  alias Conductor.Test.CardText

  @card "conductor#7"

  defp facts(body, comments \\ [], updated_at \\ "2026-12-05T10:00:00Z"),
    do: %{
      card: %Card{card: @card, body: body, updated_at: updated_at},
      comments: %Comments{card: @card, comments: comments}
    }

  defp comment(id, body, on \\ :card), do: %{id: id, body: body, on: on}

  describe "the Card text" do
    test "a change names each section that changed, and tells the Engineer to read the Card again" do
      before = CardText.valid()

      after_edit =
        CardText.valid(
          put: %{"Out of Scope" => "- The Board page.", "Why It Matters" => "It matters now."}
        )

      assert [%{key: "text:" <> key, input: "card_changed", detail: detail}] =
               Notices.of(
                 @card,
                 facts(before),
                 facts(after_edit, [], "2026-12-05T11:00:00Z"),
                 :build
               )

      assert detail == "Why It Matters, Out of Scope"

      assert key =~ ~r/\A[0-9a-f]{12}@2026-12-05T11:00:00Z\z/
    end

    test "a section that came or went, and the text above the first heading, count as changes" do
      before = "Filed by the TechLead.\n\n" <> CardText.valid()

      after_edit =
        "Filed by the Owner.\n\n" <>
          CardText.valid(drop: "Out of Scope") <> "### Open Questions\n- One.\n"

      assert [%{detail: detail}] = Notices.of(@card, facts(before), facts(after_edit), :build)
      assert detail == "the opening text, Open Questions, Out of Scope"
    end

    test "the same text, or one that differs only in line ends and spaces at the end of a line, gives no notice" do
      body = CardText.valid()
      assert Notices.of(@card, facts(body), facts(body), :build) == []

      windows = body |> String.replace("\n", "  \r\n")
      assert Notices.of(@card, facts(body), facts(windows), :build) == []
    end

    test "sections that only move name the order of the sections" do
      before = "### One\nA.\n\n### Two\nB.\n"
      after_edit = "### Two\nB.\n\n### One\nA.\n"

      assert [%{detail: "the order of the sections"}] =
               Notices.of(@card, facts(before), facts(after_edit), :build)
    end

    # conductor#677: the Engineer writes the Read-back itself, so its edit is no Input of the Engineer.
    test "a change of the Read-back alone gives no notice, nor does a Read-back that came or went" do
      empty = CardText.valid() <> "### Read-back\n\n"
      written = CardText.valid() <> "### Read-back\n- **Goal:** one.\n"

      assert Notices.of(@card, facts(empty), facts(written), :build) == []
      assert Notices.of(@card, facts(CardText.valid()), facts(written), :build) == []
      assert Notices.of(@card, facts(written), facts(CardText.valid()), :build) == []
    end

    test "a change of the Read-back and another section names the other section only" do
      before = CardText.valid() <> "### Read-back\n- **Goal:** one.\n"

      after_edit =
        CardText.valid(put: %{"Implementation Plan" => "- `lib/conductor/core/notices.ex`"}) <>
          "### Read-back\n- **Goal:** two.\n"

      assert [%{input: "card_changed", detail: "Implementation Plan"}] =
               Notices.of(@card, facts(before), facts(after_edit), :build)
    end

    test "the same new text names the same key, so ObanUniqueJob drops a repeat" do
      before = facts(CardText.valid())
      now = facts(CardText.valid(put: %{"Out of Scope" => "- More."}))
      assert Notices.of(@card, before, now, :build) == Notices.of(@card, before, now, :build)
    end
  end

  describe "the Comments" do
    test "each new Comment gives one notice of its place, with its text on one line and with no marker" do
      before = facts(CardText.valid(), [comment(1, "Old.")])

      now =
        facts(CardText.valid(), [
          comment(1, "Old."),
          comment(2, "Cover the empty list.\n\n  Thanks. <!-- from=tech-lead -->"),
          comment(3, "Rename it.", :pull_request)
        ])

      assert Notices.of(@card, before, now, :build) == [
               %{key: "comment:2", input: "new_comment", detail: "Cover the empty list. Thanks."},
               %{key: "comment:3", input: "new_pull_request_comment", detail: "Rename it."}
             ]
    end

    test "a long Comment is cut short, and the notice says so" do
      long = String.duplicate("word ", 1000)
      now = facts(CardText.valid(), [comment(9, long)])

      assert [%{detail: detail}] = Notices.of(@card, facts(CardText.valid()), now, :build)
      assert String.ends_with?(detail, " (cut short: read the whole comment)")
      assert String.length(detail) == 2000 + String.length(" (cut short: read the whole comment)")
    end
  end

  describe "when no notice comes" do
    test "a Card that is not in Build gives no notice" do
      before = facts(CardText.valid())
      now = facts(CardText.valid(put: %{"Out of Scope" => "- More."}), [comment(1, "Go.")])

      for stage <- [:draft, :review, :done],
          do: assert(Notices.of(@card, before, now, stage) == [])
    end

    test "the first read of the text or of the Comments is the state the Engineer reads at its start" do
      now = facts(CardText.valid(), [comment(1, "Go.")])

      assert Notices.of(@card, %{}, now, :build) == []
      assert Notices.of(@card, %{card: now.card}, now, :build) == []
    end
  end

  test "the Comments Fact keeps the Comments of a person and an Engineer's question only, not the other comments of Conductor or of an Engineer" do
    comments = [
      comment(1, "Approved: \"Yes.\""),
      comment(2, "Go on. <!-- from=tech-lead -->"),
      comment(3, "Conductor saved a Delay. <!-- from=conductor -->"),
      comment(4, "Review.\n<!-- code-review commit=c round=1 blocking= verdict=pass -->"),
      comment(5, "<!-- shortcuts commit=c listed= stays= -->"),
      comment(6, "<!-- approved-input-changed input=story -->\nThe Story changed."),
      comment(7, "I report to the TechLead.\n\n<!-- from=engineer -->"),
      comment(8, "Question: which lines must I change?\n\n<!-- from=engineer question -->")
    ]

    assert %Comments{card: @card, comments: kept, question: question} =
             Comments.of(@card, comments)

    assert Enum.map(kept, & &1.id) == [1, 2, 8]
    assert question == "Question: which lines must I change?"
  end

  test "a Comment with no text after an Engineer's question is a Comment of a person, and the Card waits on no question" do
    comments = [
      comment(1, "Question: which lines? <!-- from=engineer question -->"),
      comment(2, nil)
    ]

    assert %Comments{comments: kept, question: nil} = Comments.of(@card, comments)
    assert Enum.map(kept, & &1.id) == [1, 2]
    refute Comments.question?(comment(2, nil))
  end

  # conductor#650: the Engineer's own question waits on the TechLead, and is no Input of the Engineer.
  test "an Engineer's question is no Input of its Engineer; the TechLead's answer is" do
    question = comment(2, "Question: which lines? <!-- from=engineer question -->")
    answer = comment(3, "Only lib/. <!-- from=tech-lead -->")
    before = facts(CardText.valid(), [comment(1, "Go.")])

    assert Notices.of(
             @card,
             before,
             facts(CardText.valid(), [comment(1, "Go."), question]),
             :build
           ) == []

    assert [%{key: "comment:3", detail: "Only lib/."}] =
             Notices.of(
               @card,
               facts(CardText.valid(), [comment(1, "Go."), question]),
               facts(CardText.valid(), [comment(1, "Go."), question, answer]),
               :build
             )
  end
end
