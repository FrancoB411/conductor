# Each Stop Names the One Actor Who Ends It

**Date:** Mon 2026-12-21

**Status:** accepted. The TechLead filed
[card 650: Each Stop names the one Actor who ends it, and only that Actor hears of it](https://git.dendral.net/dendral/conductor/issues/650)
from the audit of the bugs of 2026-12-21. This record replaces the part of
[A Delay starts one alert](20261204204344-a-delay-starts-one-alert.md) that says that each Delay alerts the Owner. The
rest of that record stays.

## Context

Three places answered "who does this Stop wait on", and they disagreed. The Cause words and a list of Owner Causes
said "the Owner", `Known.ender/2` said "the TechLead", and each Delay emailed the Owner. In 7 days the Owner got 182
Delay emails, and about 85% were false. Every question dialog of an Engineer was `owner-decision`, also a question to
the TechLead, and no comment of the TechLead reached an Engineer in a dialog. A question that an Engineer wrote as a
comment was invisible, as the Comments Fact dropped each comment of an Engineer.

## Decision

1. **One function names the ender.** `Known.ender/2` names the one Actor who ends each Stop: the Owner, the TechLead,
   or a machine (CI, the Build queue, Conductor, or the blocker's own Stop). The words, the to-do lists, the TechLead's
   need to act and the Owner's email read only it.
2. **A new Cause, `tech-lead-decision`.** `owner-decision` held two kinds of wait, and its words named the Owner for
   both. The Owner's own approvals keep `owner-decision`: the merge of an Irreversible Card, and a permission dialog.
   An Engineer's question, a spent code review and an idle Engineer with no pull request get `tech-lead-decision`. So
   the Cause alone names the ender, and the `stops` table and the Lean laws need no new field.
   - Rejected: one Cause with an ender field on the Stop. The words would still name one person, and the table and
     the Lean laws would need a new field.
3. **An Engineer asks with a comment.** The deny rule `ask_with_comment` refuses an Engineer's question dialog. A
   comment that starts with `Question:` gets the mark `from=engineer question`. The Comments Fact keeps it, Notices
   does not type it back, and the Card waits on the TechLead while it is the newest comment on the Card. A refused
   PreToolUse hook changes no state of the session, so the refused dialog makes no Stop of the Owner.
4. **Only the ender hears of a Stop.** A Delay emails the Owner only when the Owner ends its Stop, or for
   `not-acknowledged`. Each other Delay stays on the TechLead's list, and a machine's Delay needs the TechLead to act.
   A `blocked` Stop whose blocker moves on by its own Stop is quiet, so one blocker gives one item. A blocker in Draft
   or in no column waits on the Owner's move, so the Owner ends that `blocked` Stop.
5. **`guard-refused` stays the TechLead's.** The TechLead can end it: it tells the Engineer another way on the Card,
   or asks the Owner for the grant. As an Owner's Stop, the Owner would hear of it only as a Delay, 30 minutes later.

## Consequences

- The Owner gets an email only for a Stop that the Owner ends, or for an item that the TechLead did not see in time.
- A permission dialog of an Engineer reaches the Owner only as a Delay, after its 30-minute budget. The
  `not-acknowledged` email stays the safety net of each Stop that the TechLead ends.
- The laws of the Stops check, for each Cause, that the words, the lists and the email follow the ender alone
  (`test/laws/stops_laws_test.exs`). Lean proves that each Cause names one valid ender
  (`test/laws/support/lean/StopsLemmas.lean`).
