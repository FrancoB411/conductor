defmodule Conductor.OwnerApprovalsGuideTest do
  @moduledoc """
  The guides name two approvals of the Owner only: the move of a Card into Build, and the merge of an Irreversible
  Card (conductor#84; guides/architecture/card-lifecycle.md, "The Owner's Two Approvals"). Unit level: the test reads
  the text of three guides.
  """

  use ExUnit.Case, async: true

  @guides [
    "guides/architecture/card-lifecycle.md",
    "guides/architecture/validation-and-review.md",
    "guides/architecture/security-and-policy.md"
  ]

  # The rules that conductor#84 removed: each phrase names an approval or a grant beyond the move and the merge.
  @removed [
    "start approval",
    "approval request",
    "approved the newest commit",
    "approves the newest commit",
    "time-limited grant",
    "needs a grant from the Owner",
    "LockedFilesUnchanged"
  ]

  # A sentence that names one of the two approvals, names both as two, or says there is no other one.
  @allowed ~r/move|merge|two approvals|two places|\bno\b|never/i

  test "each sentence that names an approval of the Owner names the move into Build or the merge" do
    offending =
      for guide <- @guides,
          sentence <- sentences(guide),
          sentence =~ ~r/approv/i,
          sentence =~ "Owner",
          not (sentence =~ @allowed),
          do: "#{guide}: #{sentence}"

    assert offending == []
  end

  test "no sentence names a grant of the Owner for a Card, a commit, an edit or a Check" do
    offending =
      for guide <- @guides,
          sentence <- sentences(guide),
          sentence =~ ~r/grant/i,
          sentence =~ ~r/Card|commit|edit|Check/,
          # The grant line "move <repo>#<n> into Build" is the Owner's move itself, so it is the first approval
          # (conductor#325). The grant line "merge <repo>#<n>" is the Owner's approval of the merge, the second
          # (conductor#652).
          not (sentence =~ ~r/\bno grant\b|no other grant|never|into Build|merge/i),
          do: "#{guide}: #{sentence}"

    assert offending == []
  end

  test "the guides keep no rule that conductor#84 removed" do
    for guide <- @guides, phrase <- @removed do
      refute File.read!(guide) =~ phrase, "#{guide} still says #{inspect(phrase)}"
    end
  end

  test "card-lifecycle.md holds the one home of the rule, and the other two guides link to it" do
    assert File.read!("guides/architecture/card-lifecycle.md") =~ "### The Owner's Two Approvals"

    for guide <- tl(@guides),
        do: assert(File.read!(guide) =~ "card-lifecycle.md#the-owners-two-approvals")
  end

  # The sentences of a guide: each line, split after each full stop.
  defp sentences(guide) do
    guide
    |> File.read!()
    |> String.split(~r/\n|(?<=[.!?])\s+/, trim: true)
  end
end
