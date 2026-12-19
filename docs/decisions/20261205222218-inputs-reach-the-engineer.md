# Each Input of a Card in Build Reaches Its Engineer Once, Between Turns, by the Engineer Adapter's `tell`

**Status:** accepted. The Owner approved the design in chat with the TechLead on Sat 2026-12-05: "yes if this is the
best possible design, and is model agnostic, then yes." The design is in
[card 57: The Engineer always works from the latest Card state, without a reminder or a prompt](https://git.dendral.net/dendral/conductor/issues/57).
The Engineer of card 57 chose items 4 to 6 when it built the design.

## Context

An Engineer read its Card once, at its start. When the Owner changed the Card text, or the TechLead commented on the
Card or its pull request, nothing told the Engineer to look. On Sat 2026-12-05 the TechLead typed Card changes into
the Engineers of cards 199, 200, 215 and 248 by hand. A red CI (TellEngineer) and a failed code review (the Fresh
Start) already reached the Engineer.

## Decision

1. **Core decides what changed, when and once.** An Input is a change of the Card text of a Card in Build (by its
   hash), or a new Comment of the Owner or the TechLead on the Card or its pull request (by its id on the Git host).
   The StateKeeper publishes one `InputArrived` Event for each, and the CommandPicker picks one NotifyEngineer, whose
   fingerprint names the Input, so a repeat sends nothing.
2. **A Command delivers one short notice through the Engineer Adapter's `tell`.** The notice names the sections that
   changed, or holds the Comment's text on one line. It waits until the Engineer is between turns, never mid-turn.
3. **Only the delivery belongs to the AI Coding Tool.** The prompts of the notices are files of
   `priv/prompts/engineer/`, as every prompt is ([0008](0008-prompts-in-one-folder.md)). Each tool's `tell/2` types
   a text its own way, and its `between_turns?/1` reads its own state. ClaudeCode types into its `tmux` session, as
   it types the prompt of a red CI, and reads its state line: the Engineer is between turns after the hook `Stop`,
   and stays so while it sits idle. Claude Code's idle `Notification` (60 seconds after a turn) never replaces the
   line of `Stop`, so a notice never waits for a person to prompt an idle Engineer.
4. **A Comment names its writer by its marker, not by its account.** Conductor, the TechLead and the Engineers write
   with one Gitea account. A Comment with a marker of Conductor (`from=conductor`, `code-review`, `shortcuts`,
   `approved-input-changed`) or of an Engineer (`from=engineer`) is no Input; every other Comment is.
5. **A busy Engineer makes the notice wait 30 seconds at a time.** NotifyEngineer answers Oban's snooze while the
   Engineer works on a turn or waits on a dialog. With no Engineer running, it types nothing: the next start reads the
   newest Card.
6. **The saved row of a Card keeps the ids of its Comments inside its saved Card text.** So a restart or a Deploy
   sends no notice for a Comment that the Engineer heard of, and a RollBack's old code, which reads only the keys of
   the Card text that it knows, still reads the row.

Rejected, by the Owner: a Fresh Start on each change, which loses the Engineer's context and costs tokens; the
Engineer reading the Card again by itself, which relies on the model; and a hook that pushes the change mid-turn,
which works for Claude Code only and interrupts the work.

## Consequences

- No person and no AI session passes a change of the Card text or a Comment to the Engineer.
- The first read of a Card, and the first read after a row saved before this change, is the state that the Engineer
  reads at its start, so it sends no notice.
- An Engineer that comments without the `from=engineer` marker gets its own Comment back as a notice.
- A Comment of a pull request review (a review with its line comments) is not read: only the comments of the Card's
  issue and of its pull request's issue are.
