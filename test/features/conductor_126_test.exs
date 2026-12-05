defmodule Conductor.Features.Conductor126Test do
  # Pending stubs of card 126: the tool policy closes the gaps of its first build: live grants at a session start,
  # labels by id, and the time from the StateKeeper; Part 2 lifts a rule that the Card names, as a grant does. A Draft:
  # the TechLead designs it before Build. The Card turns each stub into a Cabbage test first, then builds until it
  # passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-126.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/126
  # Design: guides/architecture/tool-policy.md#4-the-owners-override (line 109), "The Adapter closes the one gap": the
  # Adapter writes no deny rule for a command that has a live grant.
  # Build: lib/conductor/adapters/engineer/claude_code.ex reads the live grants of the Account from the StateKeeper
  # when it writes a new session's settings, and leaves out each lifted rule; with it, the labels by id in
  # lib/conductor/authorizer/tool_policy.ex, the time from the StateKeeper in lib/conductor/inputs/sensors/clock.ex and
  # one LetMe object in lib/conductor/authorizer.ex; remove the four shortcut tags that name this Card.
  # Prove: given a live grant that lifts a rule for an Account (a recorded grant Fact), when Conductor starts a new
  # session for that Account (the test Engineer records the settings), then the settings hold every deny rule but that
  # one, and the session runs the lifted command with no refusal.
  # Capacity: none. Laws: none.
  @tag card: 126
  pending "A new session gets the live grants"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/126
  # Design: guides/architecture/tool-policy.md#2-the-adapter (line 51), "The Adapter writes the coding tool's settings
  # from the policy"; the Card as a source of lifted rules is new design that the Owner approves before Build.
  # Build: the same filter in lib/conductor/adapters/engineer/claude_code.ex, fed by the paths and the commands that the
  # Card's spec names (the spec read of card 199 if built first).
  # Prove: given a Card whose spec names AGENTS.md as a deliverable, when Conductor writes the Engineer's settings, then
  # no deny rule matches an edit of AGENTS.md; a Card that names nothing keeps every deny rule.
  # Capacity: none. Laws: none.
  @tag card: 126
  pending "The Engineer settings allow a file that the Card names"
end
