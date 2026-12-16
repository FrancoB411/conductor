# A Card's Linux User Goes With Its Card

**Status:** accepted. The Owner decided on 2026-12-15, and the TechLead filed conductor#478. This record supersedes
the rule "The clone goes, unless it holds work that is not pushed" of
[The Engineer ends with its work](20261204162842-engineer-ends-with-its-work.md), and the rule that the Stop Command
comes only when the Engineer runs.

## Context

On 2026-12-15 the Owner found the Linux users of three closed Cards on the workstation, each with `systemd --user` and
dbus running. Two flaws kept them:

- `CommandPicker.stop/1` picked the Stop Command only when the Card's Engineer ran at the Card's end. The Engineers of
  dendral-dashboard#237 and dendral-platform#805 ended first, so nothing deleted their users.
- The removal of the clone kept the whole user when `git status --porcelain` printed anything, a commit was not
  pushed, or git failed. The pushed clone of alton-atland-site#20 held only `?? tests/__pycache__/`, which a test run
  made, so its user stayed.

The Owner: "No accretive patches, no new code paths. ... the whole point of individual users is to clean up after them
and not have to have a bunch code to do that." And: "Clean up code is inherently brittle. Blowing away the user is
clean."

## Decision

1. **Every `WorkEnded` picks the one Stop Command**, whether the Engineer runs or not. The Command ends the Engineer
   when it runs, as before, and then deletes the Card's Linux user.
2. **The deletion keeps nothing.** `ClaudeCode.stop/1` calls `CardUser.delete/1` directly. The check for work that is
   not pushed goes. The work of a Card lives in its pushed branch and its pull request, not in the clone.

Rejected alternatives:

- **Ignore more files in the check**, such as `__pycache__`. Each new tool brings a new file, so the list grows with
  each leftover user: the accretive patch the Owner rejected.
- **A sweeper that deletes the users of closed Cards.** It is a second code path beside the Stop Command, and the Owner
  asked for none.

## Consequences

- Each Card's Linux user lives only while its Card works (kept by
  `test/laws/every_work_end_deletes_the_user_test.exs` and `test/features/conductor_478_test.exs`).
- A commit or a file that the Engineer did not push is lost when the Card ends. The Engineer pushes its work before it
  stops; a Card that the Owner takes off the Board loses what it did not push.
- A Card that ends with no Engineer at all gets the Stop Command too. Its deletion finds no user, which the root helper
  takes as done, so the Command changes nothing.
- The TechLead deletes the three users left from before this change after it merges, through the same Command.
